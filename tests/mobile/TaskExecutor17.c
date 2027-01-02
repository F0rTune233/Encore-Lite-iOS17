// Host unit tests for Swift 6.0 TaskExecutor preference TLS stack,
// swift_job_run_on_serial_and_task_executor routing, and iOS 17 taskGroup flags forwarding.
// Compile: xcrun clang -Wall -Werror tests/mobile/TaskExecutor17.c -o /tmp/task-exec && /tmp/task-exec
#include <assert.h>
#include <pthread.h>
#include <stdio.h>

#define ENCORE_SYSTEM 17
#include "../../shims/missing/runtime/TaskEntries.c"

static void *g_last_job;
static Executor g_last_executor;
static int g_run_count;
static size_t g_last_group_flags;
static void *g_last_group;
static const void *g_last_result_type;
static int g_group_flags_count;

__attribute__((swiftcall)) Executor swift_task_getMainExecutor(void) { return (Executor){NULL, 0}; }
__attribute__((swiftcall)) void swift_job_run(void *job, Executor executor) {
    g_last_job = job;
    g_last_executor = executor;
    g_run_count++;
}
__attribute__((swiftcall)) bool swift_task_isCancelled(void *task) { return false; }
__attribute__((swiftcall)) void swift_taskGroup_initialize(void *group, const void *resultType) {
    (void)group;
    (void)resultType;
}
__attribute__((swiftcall)) void swift_taskGroup_initializeWithFlags(size_t flags, void *group, const void *resultType) {
    g_last_group_flags = flags;
    g_last_group = group;
    g_last_result_type = resultType;
    g_group_flags_count++;
}
__attribute__((swiftcall)) bool encore_is_current_executor(Executor executor) { return false; }

static bool exec_eq(Executor a, Executor b) {
    return a.identity == b.identity && a.implementation == b.implementation;
}

static int kExecA, kExecB, kExecC, kExecD;

static void *worker_thread(void *arg) {
    (void)arg;
    Executor empty = {NULL, 0};
    Executor execC = {&kExecC, 0x3333};
    Executor execD = {&kExecD, 0x4444};

    // Secondary thread starts with an empty preference stack regardless of main thread.
    assert(exec_eq(swift_task_getPreferredTaskExecutor(), empty));

    void *recC = swift_task_pushTaskExecutorPreference(execC);
    assert(recC != NULL);
    assert(exec_eq(swift_task_getPreferredTaskExecutor(), execC));

    void *recD = swift_task_pushTaskExecutorPreference(execD);
    assert(recD != NULL);
    assert(exec_eq(swift_task_getPreferredTaskExecutor(), execD));

    // Out-of-order pop removes recC while keeping top recD intact.
    swift_task_popTaskExecutorPreference(recC);
    assert(exec_eq(swift_task_getPreferredTaskExecutor(), execD));

    swift_task_popTaskExecutorPreference(recD);
    assert(exec_eq(swift_task_getPreferredTaskExecutor(), empty));

    // Leave a record pushed on thread exit to verify pthread_key destructor cleanup.
    void *leaked = swift_task_pushTaskExecutorPreference(execC);
    assert(leaked != NULL);
    assert(exec_eq(swift_task_getPreferredTaskExecutor(), execC));
    return NULL;
}

int main(void) {
    Executor empty = {NULL, 0};
    Executor execA = {&kExecA, 0x1111};
    Executor execB = {&kExecB, 0x2222};
    Executor badWitness = {&kExecA, 0};

    // 1. Initial empty state and NULL pop safety.
    assert(exec_eq(swift_task_getPreferredTaskExecutor(), empty));
    swift_task_popTaskExecutorPreference(NULL);
    assert(exec_eq(swift_task_getPreferredTaskExecutor(), empty));

    // 2. Push / get / nested push / nil-override / pop / restore.
    void *recA = swift_task_pushTaskExecutorPreference(execA);
    assert(recA != NULL);
    assert(exec_eq(swift_task_getPreferredTaskExecutor(), execA));

    void *recB = swift_task_pushTaskExecutorPreference(execB);
    assert(recB != NULL);
    assert(exec_eq(swift_task_getPreferredTaskExecutor(), execB));

    void *recEmpty = swift_task_pushTaskExecutorPreference(empty);
    assert(recEmpty != NULL);
    assert(exec_eq(swift_task_getPreferredTaskExecutor(), empty));

    swift_task_popTaskExecutorPreference(recEmpty);
    assert(exec_eq(swift_task_getPreferredTaskExecutor(), execB));

    swift_task_popTaskExecutorPreference(recB);
    assert(exec_eq(swift_task_getPreferredTaskExecutor(), execA));

    // Duplicate pop of already-removed record must be a safe no-op.
    swift_task_popTaskExecutorPreference(recB);
    assert(exec_eq(swift_task_getPreferredTaskExecutor(), execA));

    // 3. Per-thread isolation across pthreads.
    pthread_t thread;
    assert(pthread_create(&thread, NULL, worker_thread, NULL) == 0);
    assert(pthread_join(thread, NULL) == 0);
    assert(exec_eq(swift_task_getPreferredTaskExecutor(), execA));

    swift_task_popTaskExecutorPreference(recA);
    assert(exec_eq(swift_task_getPreferredTaskExecutor(), empty));

    // 4. swift_job_run_on_serial_and_task_executor routing.
    int fakeJob = 0;
    swift_job_run_on_serial_and_task_executor(NULL, execA, execB);
    assert(g_run_count == 0);

    swift_job_run_on_serial_and_task_executor(&fakeJob, execA, execB);
    assert(g_run_count == 1 && g_last_job == &fakeJob && exec_eq(g_last_executor, execA));

    swift_job_run_on_serial_and_task_executor(&fakeJob, empty, execB);
    assert(g_run_count == 2 && g_last_job == &fakeJob && exec_eq(g_last_executor, execB));

    swift_job_run_on_serial_and_task_executor(&fakeJob, empty, badWitness);
    assert(g_run_count == 3 && g_last_job == &fakeJob && exec_eq(g_last_executor, empty));

    swift_job_run_on_serial_and_task_executor(&fakeJob, empty, empty);
    assert(g_run_count == 4 && g_last_job == &fakeJob && exec_eq(g_last_executor, empty));

    // 5. swift_taskGroup_initializeWithOptions preserves discardResults bit on iOS 17.
    int fakeGroup = 0, fakeType = 0;
    swift_taskGroup_initializeWithOptions(1, &fakeGroup, &fakeType, NULL);
    assert(g_group_flags_count == 1 && g_last_group_flags == 1 && g_last_group == &fakeGroup && g_last_result_type == &fakeType);

    swift_taskGroup_initializeWithOptions(3, &fakeGroup, &fakeType, NULL);
    assert(g_group_flags_count == 2 && g_last_group_flags == 1);

    swift_taskGroup_initializeWithOptions(2, &fakeGroup, &fakeType, NULL);
    assert(g_group_flags_count == 3 && g_last_group_flags == 0);

    puts("TaskExecutor 17 tests passed");
    return 0;
}
