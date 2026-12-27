// SPDX-License-Identifier: GPL-2.0-or-later
#include "JavaRun.h"
#include "Pictures.h"

#include <dlfcn.h>
#include <jni.h>
#include <mach/mach.h>
#include <os/proc.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>

typedef jint (*CreateJava)(JavaVM **, void **, void *);

int scancore_run_java(const char *library, const char *mainClass, const char *const *options, int optionCount,
                   const char *const *arguments, int argumentCount, void (*made)(void))
{
    // Java looks its own functions up by name, so they must be visible to all.
    void *java = dlopen(library, RTLD_NOW | RTLD_GLOBAL);
    if (!java) {
        fprintf(stderr, "helper: %s\n", dlerror());
        return 1;
    }
    CreateJava create = (CreateJava)dlsym(java, "JNI_CreateJavaVM");
    if (!create) {
        fprintf(stderr, "helper: %s\n", dlerror());
        return 2;
    }
    JavaVMOption *list = calloc((size_t)optionCount, sizeof *list);
    for (int i = 0; i < optionCount; i++) list[i].optionString = (char *)options[i];
    JavaVMInitArgs init = {.version = JNI_VERSION_1_8, .nOptions = optionCount, .options = list, .ignoreUnrecognized = JNI_FALSE};
    JavaVM *vm = NULL;
    JNIEnv *env = NULL;
    const jint status = create(&vm, (void **)&env, &init);
    free(list);
    if (status != JNI_OK) {
        fprintf(stderr, "helper: Java did not start (%d)\n", (int)status);
        return 3;
    }
    // A closed pipe is an error to read, not a signal: Java without a
    // compiler ends the process on signals it does not expect.
    signal(SIGPIPE, SIG_IGN);
    scancore_pictures_register(env);
    made();

    int result = 0;
    jclass type = (*env)->FindClass(env, mainClass);
    jmethodID run = type ? (*env)->GetStaticMethodID(env, type, "main", "([Ljava/lang/String;)V") : NULL;
    if (run) {
        jobjectArray list = (*env)->NewObjectArray(env, argumentCount, (*env)->FindClass(env, "java/lang/String"), NULL);
        for (int i = 0; i < argumentCount; i++) {
            (*env)->SetObjectArrayElement(env, list, i, (*env)->NewStringUTF(env, arguments[i]));
        }
        (*env)->CallStaticVoidMethod(env, type, run, list);
    } else {
        result = 4;
    }
    if ((*env)->ExceptionCheck(env)) {
        (*env)->ExceptionDescribe(env);
        (*env)->ExceptionClear(env);
        result = 5;
    }
    (*vm)->DetachCurrentThread(vm);
    return result;
}

static int vmInfo(task_vm_info_data_t *info)
{
    mach_msg_type_number_t count = TASK_VM_INFO_COUNT;
    return task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)info, &count) == KERN_SUCCESS;
}

uint64_t scancore_footprint(void)
{
    task_vm_info_data_t info;
    return vmInfo(&info) ? info.phys_footprint : 0;
}

uint64_t scancore_footprint_peak(void)
{
    task_vm_info_data_t info;
    return vmInfo(&info) ? (uint64_t)info.ledger_phys_footprint_peak : 0;
}

uint64_t scancore_memory_left(void) { return os_proc_available_memory(); }

uint64_t scancore_executable_memory(void)
{
    uint64_t total = 0;
    vm_address_t address = 0;
    vm_size_t size = 0;
    natural_t depth = 0;
    for (;;) {
        vm_region_submap_info_data_64_t info;
        mach_msg_type_number_t count = VM_REGION_SUBMAP_INFO_COUNT_64;
        if (vm_region_recurse_64(mach_task_self(), &address, &size, &depth, (vm_region_recurse_info_t)&info, &count) != KERN_SUCCESS) break;
        if (info.is_submap) {
            depth++;
            continue;
        }
        if ((info.protection & VM_PROT_EXECUTE) && (info.protection & VM_PROT_WRITE)) total += size;
        address += size;
    }
    return total;
}
