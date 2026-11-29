#ifndef VO2G_SYSTEM_H
#define VO2G_SYSTEM_H

#include "vo2g_cf.h"

#ifdef __cplusplus
extern "C" {
#endif

/* Basic Darwin / Mach / POSIX types (32-bit ILP32 iPhoneOS 3.1.3) */
typedef unsigned int mach_port_t;
typedef uint32_t mach_port_name_t;
typedef uint32_t mach_port_right_t;
typedef int32_t mach_port_delta_t;
typedef uint32_t mach_port_mscount_t;
typedef uint32_t mach_port_type_t;
typedef uint32_t mach_port_seqno_t;
typedef int32_t integer_t;
typedef uint32_t natural_t;
typedef int kern_return_t;
typedef int mach_msg_return_t;
typedef uint32_t mach_msg_bits_t;
typedef uint32_t mach_msg_size_t;
typedef int32_t mach_msg_id_t;
typedef int32_t mach_msg_option_t;
typedef uint32_t mach_msg_timeout_t;
typedef uint32_t mach_msg_type_name_t;
typedef uint8_t mach_msg_copy_options_t;
typedef uint8_t mach_msg_descriptor_type_t;
typedef uint32_t mach_msg_trailer_type_t;
typedef uint32_t mach_msg_trailer_size_t;
typedef mach_port_t task_t;
typedef mach_port_t ipc_space_t;
typedef mach_port_t vm_map_t;
typedef uint32_t vm_address_t;
typedef uint32_t vm_size_t;
typedef int32_t pid_t;
typedef uint32_t uid_t;
typedef uint32_t gid_t;
typedef int64_t off_t;

#define KERN_SUCCESS 0

/* Mach port rights & attributes */
#define MACH_PORT_NULL                 0
#define MACH_PORT_DEAD                 ((mach_port_t)~0)
#define MACH_PORT_RIGHT_SEND           ((mach_port_right_t)0)
#define MACH_PORT_RIGHT_RECEIVE        ((mach_port_right_t)1)
#define MACH_PORT_RIGHT_SEND_ONCE      ((mach_port_right_t)2)
#define MACH_PORT_RIGHT_PORT_SET       ((mach_port_right_t)3)
#define MACH_PORT_RIGHT_DEAD_NAME      ((mach_port_right_t)4)
#define MACH_PORT_TYPE_DEAD_NAME       0x00100000U
#define MACH_PORT_LIMITS_INFO          1
#define MACH_PORT_QLIMIT_LARGE         1024
#define TASK_BOOTSTRAP_PORT            4

/* Mach notifications */
#define MACH_NOTIFY_FIRST              0100
#define MACH_NOTIFY_NO_SENDERS         (MACH_NOTIFY_FIRST + 006) /* 0x46 */
#define MACH_NOTIFY_SEND_ONCE          (MACH_NOTIFY_FIRST + 007) /* 0x47 */
#define MACH_NOTIFY_DEAD_NAME          (MACH_NOTIFY_FIRST + 010) /* 0x48 */

/* Mach message header bits, options, errors */
#define MACH_MSGH_BITS_REMOTE_MASK     0x0000001fU
#define MACH_MSGH_BITS_LOCAL_MASK      0x00001f00U
#define MACH_MSGH_BITS_COMPLEX         0x80000000U
#define MACH_MSGH_BITS(remote, local)  (((remote) & 0x1fU) | (((local) & 0x1fU) << 8))
#define MACH_MSGH_BITS_REMOTE(bits)    ((bits) & MACH_MSGH_BITS_REMOTE_MASK)
#define MACH_MSGH_BITS_LOCAL(bits)     (((bits) & MACH_MSGH_BITS_LOCAL_MASK) >> 8)
#define MACH_MSGH_BITS_IS_COMPLEX(bits) (((bits) & MACH_MSGH_BITS_COMPLEX) != 0)

#define MACH_MSG_TYPE_MOVE_RECEIVE     16
#define MACH_MSG_TYPE_MOVE_SEND        17
#define MACH_MSG_TYPE_MOVE_SEND_ONCE   18
#define MACH_MSG_TYPE_COPY_SEND        19
#define MACH_MSG_TYPE_MAKE_SEND        20
#define MACH_MSG_TYPE_MAKE_SEND_ONCE   21

#define MACH_MSG_PORT_DESCRIPTOR       0
#define MACH_MSG_OOL_DESCRIPTOR        1
#define MACH_MSG_VIRTUAL_COPY          1

#define MACH_SEND_MSG                  0x00000001
#define MACH_RCV_MSG                   0x00000002
#define MACH_SEND_TIMEOUT              0x00000010
#define MACH_RCV_TIMEOUT               0x00000100

#define MACH_MSG_SUCCESS               0x00000000
#define MACH_SEND_INVALID_DEST         0x10000003
#define MACH_SEND_TIMED_OUT            0x10000004
#define MACH_SEND_INTERRUPTED          0x10000007
#define MACH_SEND_INVALID_NOTIFY       0x10000009
#define MACH_SEND_INVALID_REPLY        0x10000009
#define MACH_RCV_INVALID_NAME          0x10004002
#define MACH_RCV_TIMED_OUT             0x10004003
#define MACH_RCV_INTERRUPTED           0x10004005
#define MACH_RCV_PORT_CHANGED          0x10004006
#define MACH_RCV_INVALID_NOTIFY        0x10004009
#define MACH_RCV_PORT_DIED             0x10004009

/* MIG errors */
#define MIG_TYPE_ERROR                 (-300)
#define MIG_REPLY_MISMATCH             (-301)
#define MIG_REMOTE_ERROR               (-302)
#define MIG_BAD_ID                     (-303)
#define MIG_BAD_ARGUMENTS              (-304)
#define MIG_NO_REPLY                   (-305)
#define MIG_ARRAY_TOO_LARGE            (-307)
#define MIG_SERVER_DIED                (-308)
#define MIG_TRAILER_ERROR              (-309)

/* 32-bit Darwin Mach message structs */
typedef struct {
    mach_msg_bits_t msgh_bits;
    mach_msg_size_t msgh_size;
    mach_port_t msgh_remote_port;
    mach_port_t msgh_local_port;
    mach_port_name_t msgh_reserved;
    mach_msg_id_t msgh_id;
} mach_msg_header_t;

typedef struct {
    mach_msg_size_t msgh_descriptor_count;
} mach_msg_body_t;

typedef struct {
    mach_port_t name;
    mach_msg_size_t pad1;
    unsigned int pad2 : 16;
    mach_msg_type_name_t disposition : 8;
    mach_msg_descriptor_type_t type : 8;
} mach_msg_port_descriptor_t;

typedef struct {
    void *address;
    mach_msg_size_t size;
    uint8_t deallocate;
    mach_msg_copy_options_t copy;
    uint8_t pad1;
    mach_msg_descriptor_type_t type;
} mach_msg_ool_descriptor_t;

typedef struct {
    unsigned char mig_vers;
    unsigned char if_vers;
    unsigned char reserved1;
    unsigned char mig_encoding;
    unsigned char int_rep;
    unsigned char char_rep;
    unsigned char float_rep;
    unsigned char reserved2;
} NDR_record_t;

typedef struct {
    uint32_t val[2];
} security_token_t;

typedef struct {
    mach_msg_trailer_type_t msgh_trailer_type;
    mach_msg_trailer_size_t msgh_trailer_size;
    mach_port_seqno_t msgh_seqno;
    security_token_t msgh_sender;
} mach_msg_security_trailer_t;

typedef struct {
    mach_msg_header_t Head;
    NDR_record_t NDR;
    kern_return_t RetCode;
} mig_reply_error_t;

typedef void (*mig_routine_t)(mach_msg_header_t *InHeadP, mach_msg_header_t *OutHeadP);

struct routine_descriptor {
    void *impl_routine;
    mig_routine_t stub_routine;
    unsigned int argc;
    unsigned int descr_count;
    void *arg_descr;
    unsigned int max_reply_msg;
};

struct mig_subsystem {
    mig_routine_t (*server)(mach_msg_header_t *);
    mach_msg_id_t start;
    mach_msg_id_t end;
    mach_msg_size_t maxsize;
    vm_address_t reserved;
    struct routine_descriptor routine[1];
};
typedef struct mig_subsystem *mig_subsystem_t;

extern NDR_record_t NDR_record;
extern mach_port_t mach_task_self_;
extern mach_port_t bootstrap_port;
extern int __is_threaded;

#define mach_task_self() (mach_task_self_)

extern mach_msg_return_t mach_msg(mach_msg_header_t *msg, mach_msg_option_t option, mach_msg_size_t send_size, mach_msg_size_t rcv_size, mach_port_name_t rcv_name, mach_msg_timeout_t timeout, mach_port_name_t notify);
extern void mach_msg_destroy(mach_msg_header_t *msg);
extern kern_return_t mach_port_allocate(ipc_space_t task, mach_port_right_t right, mach_port_name_t *name);
extern kern_return_t mach_port_deallocate(ipc_space_t task, mach_port_name_t name);
extern kern_return_t mach_port_destroy(ipc_space_t task, mach_port_name_t name);
extern kern_return_t mach_port_insert_right(ipc_space_t task, mach_port_name_t name, mach_port_t poly, mach_msg_type_name_t polyPoly);
extern kern_return_t mach_port_mod_refs(ipc_space_t task, mach_port_name_t name, mach_port_right_t right, mach_port_delta_t delta);
extern kern_return_t mach_port_request_notification(ipc_space_t task, mach_port_name_t name, mach_msg_id_t msgid, mach_port_mscount_t sync, mach_port_t notify, mach_msg_type_name_t notifyPoly, mach_port_t *previous);
extern kern_return_t mach_port_set_attributes(ipc_space_t task, mach_port_name_t name, int flavor, integer_t *port_info, unsigned int count);
extern kern_return_t mach_port_type(ipc_space_t task, mach_port_name_t name, mach_port_type_t *ptype);
extern kern_return_t task_get_special_port(task_t task, int which_port, mach_port_t *special_port);
extern kern_return_t vm_copy(vm_map_t target_task, vm_address_t source_address, vm_size_t size, vm_address_t dest_address);

extern mach_port_t mig_get_reply_port(void);
extern void mig_put_reply_port(mach_port_t reply_port);
extern void mig_dealloc_reply_port(mach_port_t reply_port);
extern void mig_deallocate(vm_address_t addr, vm_size_t size);
extern int mig_strncpy(char *dest, const char *src, int len);

extern kern_return_t bootstrap_look_up(mach_port_t bp, const char *service_name, mach_port_t *sp);
extern kern_return_t bootstrap_check_in(mach_port_t bp, const char *service_name, mach_port_t *sp);
extern kern_return_t bootstrap_register2(mach_port_t bp, const char *service_name, mach_port_t sp, uint64_t flags);

/* pthread (32-bit Darwin: sizeof(pthread_mutex_t) == 44) */
typedef unsigned long pthread_key_t;
typedef struct _opaque_pthread_mutex_t {
    long __sig;
    char __opaque[40];
} pthread_mutex_t;
#define PTHREAD_MUTEX_INITIALIZER { 0x32AAABA7L, { 0 } }
typedef struct _opaque_pthread_once_t {
    long __sig;
    char __opaque[4];
} pthread_once_t;
#define PTHREAD_ONCE_INIT { 0x30B1BCBAL, { 0 } }

extern int pthread_mutex_lock(pthread_mutex_t *mutex);
extern int pthread_mutex_unlock(pthread_mutex_t *mutex);
extern int pthread_mutex_destroy(pthread_mutex_t *mutex);
extern int pthread_once(pthread_once_t *once_control, void (*init_routine)(void));
extern int pthread_key_create(pthread_key_t *key, void (*destructor)(void *));
extern void *pthread_getspecific(pthread_key_t key);
extern int pthread_setspecific(pthread_key_t key, const void *value);

/* Spinlock helpers in libSystem.B.dylib */
extern int _spin_lock_try(volatile int *lock);
extern void _spin_unlock(volatile int *lock);

/* mmap / munmap */
#define PROT_NONE    0x00
#define PROT_READ    0x01
#define PROT_WRITE   0x02
#define MAP_PRIVATE  0x0002
#define MAP_ANON     0x1000
#define MAP_FAILED   ((void *)-1)

extern void *mmap(void *addr, size_t len, int prot, int flags, int fd, off_t offset);
extern int munmap(void *addr, size_t len);

/* AppSupport */
extern CFStringRef CPCopySharedResourcesPreferencesDomainForDomain(CFStringRef domain);
extern CFRunLoopSourceRef CPCreateMIGServerSourceWithContext(mig_subsystem_t subsystem, mach_port_t port, CFIndex order, void *context);
extern void *CPGetContextForCalloutCurrentMIGServerSource(void);

/* SpringBoardServices */
extern mach_port_t SBSSpringBoardServerPort(void);
extern void SBSetDisplayColorsInverted(mach_port_t port, Boolean inverted);
extern void SBSetZoomTouchEnabled(mach_port_t port, Boolean enabled);

/* liblockdown */
typedef void *LockdownConnectionRef;
extern LockdownConnectionRef lockdown_connect(void);
extern void lockdown_disconnect(LockdownConnectionRef conn);
extern int lockdown_set_value(LockdownConnectionRef conn, CFStringRef domain, CFStringRef key, CFTypeRef value);
extern CFTypeRef lockdown_copy_value(LockdownConnectionRef conn, CFStringRef domain, CFStringRef key);

/* Darwin launchd (libSystem.B.dylib) */
typedef struct _launch_data *launch_data_t;
typedef enum {
    LAUNCH_DATA_DICTIONARY = 1,
    LAUNCH_DATA_ARRAY = 2,
    LAUNCH_DATA_FD = 3,
    LAUNCH_DATA_INTEGER = 4,
    LAUNCH_DATA_REAL = 5,
    LAUNCH_DATA_BOOL = 6,
    LAUNCH_DATA_STRING = 7,
    LAUNCH_DATA_OPAQUE = 8,
    LAUNCH_DATA_ERRNO = 9,
    LAUNCH_DATA_MACHPORT = 10
} launch_data_type_t;

extern launch_data_t launch_data_alloc(launch_data_type_t type);
extern launch_data_t launch_data_new_string(const char *val);
extern bool launch_data_dict_insert(launch_data_t dict, launch_data_t val, const char *key);
extern launch_data_t launch_msg(const launch_data_t msg);
extern void launch_data_free(launch_data_t data);
extern launch_data_type_t launch_data_get_type(const launch_data_t data);
extern int launch_data_get_errno(const launch_data_t data);

/* Minimal POSIX / libc declarations for 32-bit iPhoneOS 3.1.3 */
typedef uint16_t mode_t;
struct vo2g_stat_buf {
    uint64_t _align[32];
};

struct timespec {
    long tv_sec;
    long tv_nsec;
};

struct group {
    char *gr_name;
    char *gr_passwd;
    gid_t gr_gid;
    char **gr_mem;
};

extern int stat(const char *path, void *buf);
extern int mkdir(const char *path, mode_t mode);
extern char *mkdtemp(char *template);
extern int unlink(const char *path);
extern int symlink(const char *path1, const char *path2);
extern int creat(const char *path, mode_t mode);
extern int close(int fd);
extern int remove(const char *path);
extern pid_t getpid(void);
extern uid_t geteuid(void);
extern gid_t getegid(void);
extern struct group *getgrnam(const char *name);
extern int nanosleep(const struct timespec *rqtp, struct timespec *rmtp);
extern int printf(const char *fmt, ...);
extern int sprintf(char *str, const char *fmt, ...);
extern int snprintf(char *str, size_t size, const char *fmt, ...);
extern char *strcpy(char *dst, const char *src);
extern void *malloc(size_t size);
extern void free(void *ptr);
extern void *memcpy(void *dst, const void *src, size_t n);
extern void *memmove(void *dst, const void *src, size_t n);
extern void *memset(void *b, int c, size_t len);
extern int memcmp(const void *s1, const void *s2, size_t n);
extern void bcopy(const void *src, void *dst, size_t len);
extern char *strerror(int errnum);
extern int *__error(void);
extern int strcmp(const char *s1, const char *s2);
extern int strncmp(const char *s1, const char *s2, size_t n);
extern char *getenv(const char *name);
extern int access(const char *path, int mode);
#define F_OK 0
extern pid_t fork(void);
extern pid_t waitpid(pid_t pid, int *stat_loc, int options);
extern void _exit(int status) __attribute__((noreturn));

/* dyld dlfcn (libSystem.B.dylib) */
#define RTLD_LAZY      0x1
#define RTLD_NOW       0x2
#define RTLD_LOCAL     0x4
#define RTLD_GLOBAL    0x8
#define RTLD_NOLOAD    0x10
#define RTLD_NEXT      ((void *)-1)
#define RTLD_DEFAULT   ((void *)-2)
extern void *dlopen(const char *path, int mode);
extern void *dlsym(void *handle, const char *symbol);
extern char *dlerror(void);
extern int dlclose(void *handle);

#ifdef __cplusplus
}
#endif

#endif /* VO2G_SYSTEM_H */
