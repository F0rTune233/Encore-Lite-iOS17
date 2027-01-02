// Entry points of the concurrency library that Swift 6 compilers call from an app's code, on iOS 16's library: it knows one kind
// of executor per actor, and no task executors, names or shields.
#include <pthread.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <stdlib.h>

#define SWIFT __attribute__((swiftcall, visibility("default"), used))
typedef struct { const void *identity; uintptr_t implementation; } Executor;
extern __attribute__((swiftcall)) Executor swift_task_getMainExecutor(void);
extern __attribute__((swiftcall)) void swift_job_run(void *job, Executor executor);
extern __attribute__((swiftcall)) bool swift_task_isCancelled(void *task);
extern __attribute__((swiftcall)) void swift_taskGroup_initialize(void *group, const void *resultType);
#if defined(ENCORE_SYSTEM) && ENCORE_SYSTEM >= 17
extern __attribute__((swiftcall)) void swift_taskGroup_initializeWithFlags(size_t flags, void *group, const void *resultType);
#endif
bool encore_is_current_executor(Executor executor) __asm__("_swift_task_isCurrentExecutor") __attribute__((swiftcall));

typedef struct TaskExecutorRecord {
    struct TaskExecutorRecord *prev;
    Executor executor;
} TaskExecutorRecord;

static pthread_once_t encore_pref_once = PTHREAD_ONCE_INIT;
static pthread_key_t encore_pref_key;

static void encore_free_pref_stack(void *ptr) {
    TaskExecutorRecord *node = (TaskExecutorRecord *)ptr;
    while (node) {
        TaskExecutorRecord *prev = node->prev;
        free(node);
        node = prev;
    }
}

static void encore_init_pref_key(void) {
    pthread_key_create(&encore_pref_key, encore_free_pref_stack);
}

static pthread_key_t encore_task_executor_key(void) {
    pthread_once(&encore_pref_once, encore_init_pref_key);
    return encore_pref_key;
}

SWIFT bool swift_task_isCurrentExecutorWithFlags(Executor executor, uintptr_t flags) { return encore_is_current_executor(executor); }
SWIFT bool swift_task_isMainExecutor(Executor executor) { return executor.identity == swift_task_getMainExecutor().identity; }
SWIFT bool swift_task_isOnExecutor(void *executor, const void *type, const void *witness) { return encore_is_current_executor((Executor){executor, (uintptr_t)witness}); }
SWIFT void swift_task_checkIsolated(Executor executor) {}               // the caller goes on, as before Swift 6
SWIFT bool swift_executor_isComplexEquality(Executor executor) { return false; }

SWIFT Executor swift_task_getPreferredTaskExecutor(void) {
    TaskExecutorRecord *head = (TaskExecutorRecord *)pthread_getspecific(encore_task_executor_key());
    return head ? head->executor : (Executor){NULL, 0};
}

SWIFT void *swift_task_pushTaskExecutorPreference(Executor executor) {
    TaskExecutorRecord *node = (TaskExecutorRecord *)malloc(sizeof(TaskExecutorRecord));
    if (!node) return NULL;
    pthread_key_t key = encore_task_executor_key();
    node->prev = (TaskExecutorRecord *)pthread_getspecific(key);
    node->executor = executor;
    if (pthread_setspecific(key, node) != 0) {
        free(node);
        return NULL;
    }
    return node;
}

SWIFT void swift_task_popTaskExecutorPreference(void *record) {
    if (!record) return;
    pthread_key_t key = encore_task_executor_key();
    TaskExecutorRecord *head = (TaskExecutorRecord *)pthread_getspecific(key);
    if (!head) return;
    if (head == record) {
        pthread_setspecific(key, head->prev);
        free(head);
        return;
    }
    // Unlink if popped out of LIFO order on the same thread; never dereference an
    // unrecognized pointer (e.g. a record pushed on another thread before suspension).
    TaskExecutorRecord *cur = head;
    while (cur->prev) {
        if (cur->prev == record) {
            TaskExecutorRecord *found = cur->prev;
            cur->prev = found->prev;
            free(found);
            return;
        }
        cur = cur->prev;
    }
}

SWIFT void swift_job_run_on_serial_and_task_executor(void *job, Executor serial, Executor preferred) {
    if (!job) return;
    Executor target = (serial.identity == NULL && preferred.identity != NULL && preferred.implementation != 0)
        ? preferred : serial;
    swift_job_run(job, target);
}

SWIFT size_t swift_concurrency_jobPriority(void *job) { return *(uint32_t *)((char *)job + 32) & 0xff; }
SWIFT uint64_t swift_task_getJobTaskId(void *job) { return *(uint32_t *)((char *)job + 36); }
SWIFT void swift_taskGroup_initializeWithOptions(size_t flags, void *group, const void *resultType, void *options) {
    (void)options;
#if defined(ENCORE_SYSTEM) && ENCORE_SYSTEM >= 17
    swift_taskGroup_initializeWithFlags(flags & 1, group, resultType);
#else
    (void)flags;
    swift_taskGroup_initialize(group, resultType);
#endif
}
// iOS 26
SWIFT const char *swift_task_getCurrentTaskName(void) { return NULL; }
SWIFT const char *swift_task_getTaskName(void *task) { return NULL; }
SWIFT void *swift_task_addPriorityEscalationHandler(void *handler, void *context) { return NULL; }
SWIFT void swift_task_removePriorityEscalationHandler(void *record) {}
SWIFT bool swift_task_cancellationShieldPush(void) { return false; }
SWIFT void swift_task_cancellationShieldPop(void) {}
SWIFT bool swift_task_hasActiveCancellationShield(void *task) { return false; }
SWIFT bool swift_task_isCancelledWithFlags(void *task, uint64_t flags) { return swift_task_isCancelled(task); }
