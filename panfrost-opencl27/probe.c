#define _GNU_SOURCE
#define CL_TARGET_OPENCL_VERSION 300
#include <CL/cl.h>
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* Exercise the private runtime without changing the system ICD search path. */
int main(int argc, char **argv)
{
    if (argc > 2) {
        fprintf(stderr, "Usage: %s [runtime-directory]\n", argv[0]);
        return 2;
    }
    const char *runtime_dir = argc == 2 ? argv[1] : "/vendor/lib64/panfrost-opencl27";
    const char *deps[] = {"libc++_shared.so", "libLLVM.so", "libLLVMSPIRVLib.so",
                          "libclang-cpp.so"};
    char path[4096];
    for (unsigned i = 0; i < sizeof(deps) / sizeof(deps[0]); i++) {
        if (snprintf(path, sizeof(path), "%s/%s", runtime_dir, deps[i]) >= (int)sizeof(path))
            return 2;
        if (!dlopen(path, RTLD_NOW | RTLD_LOCAL)) {
            fprintf(stderr, "Dependency %s: %s\n", deps[i], dlerror());
            return 3;
        }
    }
    if (argc == 1)
        snprintf(path, sizeof(path), "/vendor/etc/panfrost-opencl27/icd");
    else
        snprintf(path, sizeof(path), "%s/icd", runtime_dir);
    if (setenv("OCL_ICD_VENDORS", path, 1)) return 2;
    snprintf(path, sizeof(path), "%s/libOpenCL.so", runtime_dir);
    void *lib = dlopen(path, RTLD_NOW | RTLD_LOCAL);
    if (!lib) {
        fprintf(stderr, "Provider: %s\n", dlerror());
        return 3;
    }
#define LOAD(name) __typeof__(&name) p_##name = (__typeof__(&name))dlsym(lib, #name); \
    if (!p_##name) { fprintf(stderr, "Missing %s\n", #name); return 4; }
    LOAD(clGetPlatformIDs); LOAD(clGetPlatformInfo); LOAD(clGetDeviceIDs);
    LOAD(clGetDeviceInfo); LOAD(clCreateContext); LOAD(clCreateCommandQueue);
    LOAD(clCreateProgramWithSource); LOAD(clBuildProgram); LOAD(clGetProgramBuildInfo);
    LOAD(clCreateKernel); LOAD(clCreateBuffer); LOAD(clSetKernelArg);
    LOAD(clEnqueueNDRangeKernel); LOAD(clEnqueueReadBuffer); LOAD(clFinish);
    LOAD(clReleaseMemObject); LOAD(clReleaseKernel); LOAD(clReleaseProgram);
    LOAD(clReleaseCommandQueue); LOAD(clReleaseContext);
    cl_uint count = 0;
    cl_platform_id platform;
    cl_int err = p_clGetPlatformIDs(1, &platform, &count);
    if (err || !count) { fprintf(stderr, "Platforms: %d count=%u\n", err, count); return 5; }
    char text[512] = {0};
    p_clGetPlatformInfo(platform, CL_PLATFORM_VERSION, sizeof(text), text, NULL);
    printf("Platform: %s\n", text);
    cl_device_id device;
    err = p_clGetDeviceIDs(platform, CL_DEVICE_TYPE_GPU, 1, &device, &count);
    if (err || !count) { fprintf(stderr, "GPU devices: %d count=%u\n", err, count); return 6; }
    p_clGetDeviceInfo(device, CL_DEVICE_NAME, sizeof(text), text, NULL);
    printf("GPU: %s\n", text);
    p_clGetDeviceInfo(device, CL_DEVICE_VERSION, sizeof(text), text, NULL);
    printf("Device API: %s\n", text);
    cl_context context = p_clCreateContext(NULL, 1, &device, NULL, NULL, &err);
    if (!context || err) return 7;
    cl_command_queue queue = p_clCreateCommandQueue(context, device, 0, &err);
    if (!queue || err) return 7;
    const char *source = "__kernel void check(__global uint *x) { uint i = get_global_id(0); x[i] = i * 7 + 3; }";
    cl_program program = p_clCreateProgramWithSource(context, 1, &source, NULL, &err);
    if (!program || err) return 8;
    err = p_clBuildProgram(program, 1, &device, "", NULL, NULL);
    if (err) {
        char log[8192] = {0};
        p_clGetProgramBuildInfo(program, device, CL_PROGRAM_BUILD_LOG, sizeof(log), log, NULL);
        fprintf(stderr, "Build: %d\n%s\n", err, log);
        return 8;
    }
    cl_kernel kernel = p_clCreateKernel(program, "check", &err);
    if (!kernel || err) return 9;
    cl_uint result[256] = {0};
    cl_mem buffer = p_clCreateBuffer(context, CL_MEM_WRITE_ONLY, sizeof(result), NULL, &err);
    if (!buffer || err) return 9;
    err = p_clSetKernelArg(kernel, 0, sizeof(buffer), &buffer);
    const size_t global = 256;
    if (!err) err = p_clEnqueueNDRangeKernel(queue, kernel, 1, NULL, &global, NULL, 0, NULL, NULL);
    if (!err) err = p_clEnqueueReadBuffer(queue, buffer, CL_TRUE, 0, sizeof(result), result, 0, NULL, NULL);
    if (!err) err = p_clFinish(queue);
    int ok = !err;
    for (unsigned i = 0; i < 256 && ok; i++) ok = result[i] == i * 7 + 3;
    printf("Compute readback: %s error=%d first=%u last=%u\n",
           ok ? "PASS" : "FAIL", err, result[0], result[255]);
    p_clReleaseMemObject(buffer); p_clReleaseKernel(kernel); p_clReleaseProgram(program);
    p_clReleaseCommandQueue(queue); p_clReleaseContext(context);
    return ok ? 0 : 10;
}
