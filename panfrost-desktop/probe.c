#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <GLES3/gl3.h>
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

int main(int argc, char **argv)
{
#ifdef PANFROST_PRIVATE_DESKTOP
    const char *dir = getenv("PANFROST_DESKTOP_DIR");
    if (!dir) dir = "/vendor/lib64/panfrost-desktop";
    char path[4096];
    snprintf(path, sizeof(path), "%s/libgallium-27.0.0-devel.so", dir);
    if (!dlopen(path, RTLD_NOW | RTLD_LOCAL)) {
        fprintf(stderr, "Gallium: %s\n", dlerror());
        return 7;
    }
    snprintf(path, sizeof(path), "%s/libEGL_panfrost_desktop.so", dir);
    void *library = dlopen(path, RTLD_NOW | RTLD_LOCAL);
    if (!library) { fprintf(stderr, "EGL: %s\n", dlerror()); return 7; }
#define LOAD_EGL(name) typedef __typeof__(&name) name##_fn; \
    name##_fn name = (name##_fn)dlsym(library, #name); \
    if (!name) { fprintf(stderr, "Missing %s\n", #name); return 7; }
    LOAD_EGL(eglGetDisplay); LOAD_EGL(eglInitialize); LOAD_EGL(eglGetError);
    LOAD_EGL(eglQueryString); LOAD_EGL(eglBindAPI); LOAD_EGL(eglChooseConfig);
    LOAD_EGL(eglCreateContext); LOAD_EGL(eglCreatePbufferSurface);
    LOAD_EGL(eglMakeCurrent); LOAD_EGL(eglGetProcAddress); LOAD_EGL(eglDestroySurface);
    LOAD_EGL(eglDestroyContext); LOAD_EGL(eglTerminate);
    setenv("EGL_PLATFORM", "surfaceless", 1);
    int desktop = argc == 1 || !strcmp(argv[1], "gl");
#else
    int desktop = argc > 1 && !strcmp(argv[1], "gl");
#endif
    EGLDisplay display = eglGetDisplay(EGL_DEFAULT_DISPLAY);
    EGLint major, minor, count = 0;
    if (!eglInitialize(display, &major, &minor)) {
        fprintf(stderr, "eglInitialize: 0x%x\n", eglGetError());
        return 1;
    }
    printf("EGL %d.%d APIs: %s\n", major, minor,
           eglQueryString(display, EGL_CLIENT_APIS));
    if (!eglBindAPI(desktop ? EGL_OPENGL_API : EGL_OPENGL_ES_API)) {
        fprintf(stderr, "eglBindAPI: 0x%x\n", eglGetError());
        return 2;
    }
    EGLint config_attrs[] = {
        EGL_SURFACE_TYPE, EGL_PBUFFER_BIT,
        EGL_RENDERABLE_TYPE, desktop ? EGL_OPENGL_BIT : EGL_OPENGL_ES3_BIT_KHR,
        EGL_RED_SIZE, 8, EGL_GREEN_SIZE, 8, EGL_BLUE_SIZE, 8, EGL_NONE
    };
    EGLConfig config;
    if (!eglChooseConfig(display, config_attrs, &config, 1, &count) || !count) {
        fprintf(stderr, "eglChooseConfig: count=%d error=0x%x\n", count, eglGetError());
        return 3;
    }
    EGLint context_attrs[] = {
        EGL_CONTEXT_MAJOR_VERSION_KHR, 3,
        EGL_CONTEXT_MINOR_VERSION_KHR, 1, EGL_NONE
    };
    EGLContext context = eglCreateContext(display, config, EGL_NO_CONTEXT, context_attrs);
    EGLint surface_attrs[] = {EGL_WIDTH, 16, EGL_HEIGHT, 16, EGL_NONE};
    EGLSurface surface = eglCreatePbufferSurface(display, config, surface_attrs);
    if (context == EGL_NO_CONTEXT || surface == EGL_NO_SURFACE ||
        !eglMakeCurrent(display, surface, surface, context)) {
        fprintf(stderr, "context/surface: 0x%x\n", eglGetError());
        return 4;
    }
    typedef const GLubyte *(*GetString)(GLenum);
    typedef void (*ClearColor)(GLfloat, GLfloat, GLfloat, GLfloat);
    typedef void (*Clear)(GLbitfield);
    typedef void (*ReadPixels)(GLint, GLint, GLsizei, GLsizei, GLenum, GLenum, void *);
    typedef GLenum (*GetError)(void);
    GetString get_string = (GetString)eglGetProcAddress("glGetString");
    ClearColor clear_color = (ClearColor)eglGetProcAddress("glClearColor");
    Clear clear = (Clear)eglGetProcAddress("glClear");
    ReadPixels read_pixels = (ReadPixels)eglGetProcAddress("glReadPixels");
    GetError get_error = (GetError)eglGetProcAddress("glGetError");
    if (!get_string || !clear_color || !clear || !read_pixels || !get_error)
        return 5;
    printf("GL_VERSION: %s\nGL_RENDERER: %s\n",
           get_string(GL_VERSION), get_string(GL_RENDERER));
    clear_color(1, 0, 0, 1);
    clear(GL_COLOR_BUFFER_BIT);
    unsigned char pixel[4] = {0};
    read_pixels(0, 0, 1, 1, GL_RGBA, GL_UNSIGNED_BYTE, pixel);
    GLenum error = get_error();
    printf("Readback: %u %u %u %u GL error=0x%x\n",
           pixel[0], pixel[1], pixel[2], pixel[3], error);
    int ok = !error && pixel[0] > 240 && pixel[1] < 16 && pixel[2] < 16;
    eglMakeCurrent(display, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
    eglDestroySurface(display, surface);
    eglDestroyContext(display, context);
    eglTerminate(display);
    return ok ? 0 : 6;
}
