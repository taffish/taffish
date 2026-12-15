/* Linux, LP64. The caller owns argv, envp, the working directory and pipe
 * ends. The child never re-enters a Lisp runtime after fork. */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stddef.h>
#include <stdint.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <unistd.h>

/* Enumerate the child's own descriptor table after fork. A parent-side list
 * races concurrent opens. A loop up to RLIMIT_NOFILE misses descriptors left
 * open above a lowered limit. Use the kernel ABI without allocating a DIR. */
struct fd_entry {
    uint64_t ino;
    int64_t offset;
    unsigned short size;
    unsigned char type;
    char name[];
};
_Static_assert(offsetof(struct fd_entry, name) == 19, "Linux getdents64 ABI");
_Static_assert(sizeof(uintptr_t) == 8, "Han launch plan requires LP64");

static int close_extra(int report)
{
    int dir = open("/proc/self/fd", O_RDONLY | O_DIRECTORY | O_CLOEXEC);
    if (dir < 0) return -1;
    for (;;) {
        union { uint64_t align; char bytes[4096]; } block;
        long n = syscall(SYS_getdents64, dir, block.bytes, sizeof block.bytes);
        if (n < 0 && errno == EINTR) continue;
        if (n <= 0) return n < 0 ? -1 : close(dir);
        for (long pos = 0; pos < n;) {
            struct fd_entry *entry = (void *)(block.bytes + pos);
            if (entry->size <= offsetof(struct fd_entry, name) || entry->size > n - pos) {
                errno = EIO;
                return -1;
            }
            int fd = 0;
            for (const char *s = entry->name; *s >= '0' && *s <= '9'; ++s)
                fd = 10 * fd + (*s - '0'); /* procfs returns decimal int fds */
            if (fd > 2 && fd != dir && fd != report && close(fd) < 0 && errno != EINTR)
                return -1;
            pos += entry->size;
        }
    }
}

/* Exec resets caught signals. Do so before unblocking, retaining ignored
 * signals except for the three Han explicitly restores to default. */
static int reset_signals(void)
{
    struct sigaction before, action = { .sa_handler = SIG_DFL };
    sigemptyset(&action.sa_mask);
    for (int s = 1; s < NSIG; ++s) {
        if (s == SIGKILL || s == SIGSTOP) continue;
        if (sigaction(s, NULL, &before) < 0) {
            if (errno == EINVAL) continue; /* glibc reserves two signals */
            return -1;
        }
        if (before.sa_handler == SIG_DFL) continue;
        if (before.sa_handler == SIG_IGN && s != SIGINT && s != SIGPIPE && s != SIGTERM)
            continue;
        if (sigaction(s, &action, NULL) < 0) return -1;
    }
    return sigprocmask(SIG_SETMASK, &action.sa_mask, NULL);
}

static void launch(const uintptr_t *plan, int report)
{
    char *const *argv = (void *)plan[0];
    if (plan[3] && setsid() < 0) return;
    if (plan[2] && chdir((const char *)plan[2]) < 0) return;
    for (int i = 0; i < 3; ++i) {
        int fd = (int)plan[4 + i];
        if (!fd) fd = open("/dev/null", i ? O_WRONLY : O_RDONLY);
        if (fd < 0 || (fd != i && dup2(fd, i) < 0)) return;
    }
    if (close_extra(report) < 0 || reset_signals() < 0) return;
    execve(argv[0], argv, (void *)plan[1]);
}

/* LispWorks collects child exits even before a wait record exists. For
 * that runtime hold the child until the parent registers its exact PID.
 * The request and reply each fit in an atomic pipe write. */
struct registration {
    int gate[2];
    int report;
    pid_t pid;
};
_Static_assert(sizeof(struct registration) == 16, "LispWorks registration ABI");

static void reap(pid_t pid)
{
    while (waitpid(pid, NULL, 0) < 0 && errno == EINTR) {}
}

/* A successful exec closes the writer. A child that exits 127 after exec
 * is still a successful launch. Only the wait owner handles its status. */
static int result(int fd, pid_t pid)
{
    int err;
    ssize_t n;
    do n = read(fd, &err, sizeof err); while (n < 0 && errno == EINTR);
    close(fd);
    if (n == 0) return pid;
    if (n != sizeof err) {
        err = EIO;
        kill(pid, SIGKILL);
    }
    return -err;
}

int han_confirm(const uintptr_t *plan)
{
    struct registration *reg = (void *)plan[7];
    unsigned char go = plan[8] != 0;
    ssize_t n;
    /* Retain the read end through the write to avoid SIGPIPE even if the
     * child has already been terminated externally. */
    do n = write(reg->gate[1], &go, 1); while (n < 0 && errno == EINTR);
    close(reg->gate[1]);
    close(reg->gate[0]);
    if (n != 1) kill(reg->pid, SIGKILL);
    int status = result(reg->report, reg->pid);
    if (!go) reap(reg->pid);
    return n == 1 ? status : -EIO;
}

int han_launch(const uintptr_t *plan)
{
    struct registration *reg = (void *)plan[7];
    int pipefd[2], err;
    sigset_t block, saved;
    sigfillset(&block);
    if (pipe2(pipefd, O_CLOEXEC) < 0) return -errno;
    if (pipefd[1] < 3) {
        int copy = fcntl(pipefd[1], F_DUPFD_CLOEXEC, 3);
        if (copy < 0) goto failed;
        close(pipefd[1]);
        pipefd[1] = copy;
    }
    if (reg && pipe2(reg->gate, O_CLOEXEC) < 0) goto failed;
    pid_t pid = -1;
    if (sigprocmask(SIG_SETMASK, &block, &saved) == 0) {
        pid = fork();
        if (pid == 0) {
            close(pipefd[0]);
            if (reg) {
                close(reg->gate[1]);
                unsigned char go;
                ssize_t n;
                do n = read(reg->gate[0], &go, 1); while (n < 0 && errno == EINTR);
                if (n != 1) {
                    err = n < 0 ? errno : EIO;
                    goto rejected;
                }
                if (!go) _exit(127);
                close(reg->gate[0]);
            }
            launch(plan, pipefd[1]);
            err = errno;
rejected:
            while (write(pipefd[1], &err, sizeof err) < 0 && errno == EINTR) {}
            _exit(127);
        }
        err = errno;
        sigprocmask(SIG_SETMASK, &saved, NULL);
    } else {
        err = errno;
    }
    close(pipefd[1]);
    if (pid < 0) {
        close(pipefd[0]);
        if (reg) {
            close(reg->gate[0]);
            close(reg->gate[1]);
        }
        return -err;
    }
    if (reg) {
        reg->report = pipefd[0];
        reg->pid = pid;
        return pid;
    }
    int status = result(pipefd[0], pid);
    if (status < 0) reap(pid);
    return status;

failed:
    err = errno;
    close(pipefd[0]);
    close(pipefd[1]);
    return -err;
}
