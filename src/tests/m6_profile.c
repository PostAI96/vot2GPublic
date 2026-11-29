/* VOT2G Milestone 6 RAM and CPU profiler for the iPhone 2G (412 MHz ARM1176, 128 MB).
 *
 * Samples, every --interval seconds for --count samples:
 *   - the whole phone: free, active, inactive and wired memory (host_statistics HOST_VM_INFO) and
 *     the CPU busy share since the previous sample (HOST_CPU_LOAD_INFO ticks);
 *   - each process given as pid:name (scripts/m6_profile.sh passes SpringBoard, vot, voiced and the
 *     running UIKit applications from launchctl): resident and virtual size and CPU share
 *     (task_for_pid + TASK_BASIC_INFO user+system time; needs root).
 * Prints one CSV line per sample and process, then a summary with the peak resident size and the
 * mean CPU share of each process, so a run with VoiceOver off can be compared with one with it on.
 * Read-only: it only asks the kernel for statistics.
 *
 * Usage: m6_profile [--interval S] [--count N] pid:name [pid:name ...] */
#include "vo2g_system.h"

extern int strcmp(const char *a, const char *b);
extern long strtol(const char *str, char **endptr, int base);
extern char *strchr(const char *s, int c);
extern int fflush(void *stream);
extern unsigned int sleep(unsigned int seconds);
extern int gettimeofday(void *tv, void *tz);

typedef int vot2g_integer_t;
typedef unsigned int vot2g_natural_t;
typedef struct { vot2g_integer_t seconds; vot2g_integer_t microseconds; } vot2g_time_value_t;
typedef struct {
    vot2g_integer_t suspend_count;
    unsigned int virtual_size;
    unsigned int resident_size;
    vot2g_time_value_t user_time;
    vot2g_time_value_t system_time;
    vot2g_integer_t policy;
} vot2g_task_basic_info;
typedef struct {
    vot2g_natural_t free_count, active_count, inactive_count, wire_count, zero_fill_count, reactivations,
        pageins, pageouts, faults, cow_faults, lookups, hits, purgeable_count, purges, speculative_count;
} vot2g_vm_statistics;
typedef struct { vot2g_natural_t cpu_ticks[4]; } vot2g_cpu_load_info; /* user, system, idle, nice */

extern mach_port_t mach_host_self(void);
extern kern_return_t task_for_pid(mach_port_t target, int pid, mach_port_t *task);
extern kern_return_t task_info(mach_port_t task, int flavor, vot2g_integer_t *info, vot2g_natural_t *count);
extern kern_return_t host_statistics(mach_port_t host, int flavor, vot2g_integer_t *info, vot2g_natural_t *count);
extern kern_return_t host_page_size(mach_port_t host, unsigned int *size);
/* libproc (xnu-1357): works for root without task_for_pid, which iPhone OS 3 refuses even to root. */
struct vot2g_proc_taskinfo {
    uint64_t pti_virtual_size, pti_resident_size, pti_total_user, pti_total_system, pti_threads_user, pti_threads_system;
    int32_t pti_policy, pti_faults, pti_pageins, pti_cow_faults, pti_messages_sent, pti_messages_received,
        pti_syscalls_mach, pti_syscalls_unix, pti_csw, pti_threadnum, pti_numrunning, pti_priority;
};
extern int proc_pidinfo(int pid, int flavor, uint64_t arg, void *buffer, int buffersize);
typedef struct { uint32_t numer; uint32_t denom; } vot2g_timebase;
extern kern_return_t mach_timebase_info(vot2g_timebase *info);
#define VOT2G_PROC_PIDTASKINFO 4

#define VOT2G_TASK_BASIC_INFO 4
#define VOT2G_HOST_VM_INFO 2
#define VOT2G_HOST_CPU_LOAD_INFO 3
#define VOT2G_MAX_PROCS 24

typedef struct {
    int pid;
    char name[48];
    mach_port_t task;
    double lastCPU;
    double cpuSum;
    int cpuSamples;
    unsigned int peakRSS;
    int alive;
} VOT2GProc;

static double now_seconds(void) {
    struct { long sec; int usec; } tv = { 0, 0 };
    gettimeofday(&tv, NULL);
    return (double)tv.sec + (double)tv.usec / 1e6;
}

static double task_cpu_seconds(const vot2g_task_basic_info *b) {
    return (double)b->user_time.seconds + b->user_time.microseconds / 1e6 +
           (double)b->system_time.seconds + b->system_time.microseconds / 1e6;
}

int main(int argc, char **argv) {
    int interval = 5, count = 12, n = 0;
    VOT2GProc procs[VOT2G_MAX_PROCS];
    for (int i = 1; i < argc; i++) {
        if (strcmp(argv[i], "--interval") == 0 && i + 1 < argc) {
            interval = (int)strtol(argv[++i], NULL, 10);
        } else if (strcmp(argv[i], "--count") == 0 && i + 1 < argc) {
            count = (int)strtol(argv[++i], NULL, 10);
        } else if (n < VOT2G_MAX_PROCS) {
            char *colon = strchr(argv[i], ':');
            VOT2GProc *p = &procs[n];
            p->pid = (int)strtol(argv[i], NULL, 10);
            snprintf(p->name, sizeof(p->name), "%s", colon != NULL ? colon + 1 : argv[i]);
            p->task = MACH_PORT_NULL;
            kern_return_t tkr = (p->pid > 0) ? task_for_pid(mach_task_self(), p->pid, &p->task) : (kern_return_t)5 /* KERN_FAILURE */;
            struct vot2g_proc_taskinfo probe;
            p->alive = (tkr == KERN_SUCCESS) ? 1
                     : (p->pid > 0 && proc_pidinfo(p->pid, VOT2G_PROC_PIDTASKINFO, 0, &probe, sizeof(probe)) == (int)sizeof(probe)) ? 2 : 0;
            p->lastCPU = -1.0;
            p->cpuSum = 0.0;
            p->cpuSamples = 0;
            p->peakRSS = 0;
            if (!p->alive) {
                printf("# %s (pid %d): neither task_for_pid (kr 0x%x) nor proc_pidinfo works (not root, or no such process)\n",
                       p->name, p->pid, (unsigned)tkr);
            }
            n++;
        }
    }
    if (interval < 1) {
        interval = 1;
    }
    mach_port_t host = mach_host_self();
    unsigned int page = 4096;
    host_page_size(host, &page);
    vot2g_cpu_load_info lastLoad = { { 0, 0, 0, 0 } };
    int haveLoad = 0;
    double lastTime = now_seconds();
    double busySum = 0.0;
    int busySamples = 0;
    unsigned int minFree = 0xffffffffu;
    printf("sample,seconds,what,resident_kb,virtual_kb,cpu_percent,free_kb,active_kb,inactive_kb,wired_kb\n");
    for (int s = 0; s <= count; s++) {
        double t = now_seconds();
        double dt = t - lastTime;
        lastTime = t;
        vot2g_vm_statistics vm;
        vot2g_natural_t vmCount = sizeof(vm) / sizeof(vot2g_natural_t);
        memset(&vm, 0, sizeof(vm));
        host_statistics(host, VOT2G_HOST_VM_INFO, (vot2g_integer_t *)&vm, &vmCount);
        vot2g_cpu_load_info load;
        vot2g_natural_t loadCount = sizeof(load) / sizeof(vot2g_natural_t);
        double busy = -1.0;
        if (host_statistics(host, VOT2G_HOST_CPU_LOAD_INFO, (vot2g_integer_t *)&load, &loadCount) == KERN_SUCCESS) {
            if (haveLoad) {
                double used = (double)(load.cpu_ticks[0] - lastLoad.cpu_ticks[0]) + (double)(load.cpu_ticks[1] - lastLoad.cpu_ticks[1]) +
                              (double)(load.cpu_ticks[3] - lastLoad.cpu_ticks[3]);
                double total = used + (double)(load.cpu_ticks[2] - lastLoad.cpu_ticks[2]);
                busy = (total > 0.0) ? 100.0 * used / total : 0.0;
                busySum += busy;
                busySamples++;
            }
            lastLoad = load;
            haveLoad = 1;
        }
        unsigned int freeKB = vm.free_count * (page / 1024);
        if (freeKB < minFree) {
            minFree = freeKB;
        }
        printf("%d,%.1f,phone,,,%.1f,%u,%u,%u,%u\n", s, s * (double)interval, busy, freeKB, vm.active_count * (page / 1024),
               vm.inactive_count * (page / 1024), vm.wire_count * (page / 1024));
        for (int i = 0; i < n; i++) {
            VOT2GProc *p = &procs[i];
            if (!p->alive) {
                continue;
            }
            vot2g_task_basic_info b;
            vot2g_natural_t bCount = sizeof(b) / sizeof(vot2g_natural_t);
            if (p->alive == 2) {
                struct vot2g_proc_taskinfo ti;
                if (proc_pidinfo(p->pid, VOT2G_PROC_PIDTASKINFO, 0, &ti, sizeof(ti)) != (int)sizeof(ti)) {
                    printf("%d,%.1f,%s,,,,,,,\n", s, s * (double)interval, p->name);
                    p->alive = 0;
                    continue;
                }
                /* pti_total_* are Mach absolute-time units; convert to seconds with the timebase. */
                static vot2g_timebase tb = { 0, 0 };
                if (tb.denom == 0) {
                    mach_timebase_info(&tb);
                }
                double ns = ((double)ti.pti_total_user + (double)ti.pti_total_system) * (double)tb.numer / (double)tb.denom;
                memset(&b, 0, sizeof(b));
                b.resident_size = (unsigned int)ti.pti_resident_size;
                b.virtual_size = (unsigned int)ti.pti_virtual_size;
                b.user_time.seconds = (vot2g_integer_t)(ns / 1e9);
                b.user_time.microseconds = (vot2g_integer_t)((ns - (double)b.user_time.seconds * 1e9) / 1e3);
            } else if (task_info(p->task, VOT2G_TASK_BASIC_INFO, (vot2g_integer_t *)&b, &bCount) != KERN_SUCCESS) {
                printf("%d,%.1f,%s,,,,,,,\n", s, s * (double)interval, p->name);
                p->alive = 0;
                continue;
            }
            double cpu = task_cpu_seconds(&b);
            double share = -1.0;
            if (p->lastCPU >= 0.0 && dt > 0.0) {
                share = 100.0 * (cpu - p->lastCPU) / dt;
                p->cpuSum += share;
                p->cpuSamples++;
            }
            p->lastCPU = cpu;
            if (b.resident_size > p->peakRSS) {
                p->peakRSS = b.resident_size;
            }
            printf("%d,%.1f,%s,%u,%u,%.1f,,,,\n", s, s * (double)interval, p->name, b.resident_size / 1024,
                   b.virtual_size / 1024, share);
        }
        fflush(NULL);
        if (s < count) {
            sleep((unsigned int)interval);
        }
    }
    printf("# summary: phone CPU busy mean %.1f%%, lowest free memory %u KB\n",
           busySamples > 0 ? busySum / busySamples : 0.0, minFree);
    for (int i = 0; i < n; i++) {
        VOT2GProc *p = &procs[i];
        printf("# summary: %s (pid %d): peak resident %u KB, mean CPU %.1f%%\n", p->name, p->pid, p->peakRSS / 1024,
               p->cpuSamples > 0 ? p->cpuSum / p->cpuSamples : 0.0);
    }
    fflush(NULL);
    return 0;
}
