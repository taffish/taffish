# `han.host:file-info`

[简体中文](file-info.zh-CN.md)

*Function*

## Syntax

```text
(han.host:file-info path &key (follow-links nil)) → properties
```

## Description

Inspect a literal Unix filename or concrete physical pathname. By default the final symlink itself is inspected, even if dangling. A true `follow-links` inspects its target. Trailing slashes are stripped except at the root. Parent components are resolved normally. Unavailable entries signal `file-operation-error`. A missing entry and a failed follow of a dangling link can both report ENOENT.

The result is a fresh property list. `:type` is `:regular`, `:directory`, `:symlink`, `:fifo`, `:socket`, `:character-device`, `:block-device` or `:other`. `:mode` contains permission and special bits masked with `#o7777`. `:uid` is the owner, `:nlink` the hard link count, `:device` and `:inode` the local file identity and `:size` the size in bytes. `:mtime-ns` and `:ctime-ns` give modification and status-change times in nanoseconds since the Unix epoch, with filesystem-dependent precision.

The snapshot cannot validate a later open. Use `read-regular-file-octets` to check properties on the descriptor being read. The native stat layouts supported by the SBCL and LispWorks adapters are Apple Silicon macOS and Linux x86-64.

## Examples

Inspect a directory through a physical pathname.

```lisp
(getf (han.host:file-info #p"/" :follow-links t) :type)
;; => :DIRECTORY
```

Inspect a newly created empty file.

```lisp
(let* ((dir (han.host:make-private-directory (han.host:temporary-directory)))
       (path (concatenate 'string dir "sample")))
  (unwind-protect
       (progn
         (han.host:write-file-octets-exclusive path
                                               (make-array 0 :element-type '(unsigned-byte 8)))
         (let ((m (han.host:file-info path)))
           (list (getf m :type) (getf m :size) (getf m :nlink))))
    (han.host:delete-directory-tree-checked dir)))
;; => (:REGULAR 0 1)
```

[`han.host:read-regular-file-octets`](read-regular-file-octets.md) · [`han.host:user-id`](user-id.md) · [`han.host:set-file-permissions`](set-file-permissions.md) · [Source](../../../host/files.lisp) · [Index](../README.md)
