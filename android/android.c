// Gegenstueck zu src/core/platform.zig, so wie web/library.js fuer den Browser:
// Speichern, Finger, Zurueck-Taste und Log. raylib bringt den Rest fuer Android mit.
#include <EGL/egl.h>
#include <android/log.h>
#include <android_native_app_glue.h>
#include <dlfcn.h>
#include <jni.h>
#include <stdio.h>

struct android_app *GetAndroidApp(void); // rcore_android.c

static struct {
    float x, y;
    int down;
    // Schneller Tipp: gedrueckt und losgelassen zwischen zwei Bildern soll trotzdem ankommen,
    // und zwar dort, wo er angefangen hat
    int tapped;
    float start_x, start_y;
    int back;
} input = { .x = -1, .y = -1 };

static int32_t (*raylib_input)(struct android_app *app, AInputEvent *event);

static int32_t on_input(struct android_app *app, AInputEvent *event) {
    if (AInputEvent_getType(event) == AINPUT_EVENT_TYPE_KEY && AKeyEvent_getKeyCode(event) == AKEYCODE_BACK) {
        if (AKeyEvent_getAction(event) == AKEY_EVENT_ACTION_DOWN && AKeyEvent_getRepeatCount(event) == 0) input.back = 1;
        return 1;
    }
    if (AInputEvent_getType(event) == AINPUT_EVENT_TYPE_MOTION && (AInputEvent_getSource(event) & AINPUT_SOURCE_CLASS_POINTER)) {
        // Nur der erste Finger zaehlt, er hat immer die Nummer 0
        for (size_t i = 0; i < AMotionEvent_getPointerCount(event); i++) {
            if (AMotionEvent_getPointerId(event, i) != 0) continue;
            input.x = AMotionEvent_getX(event, i);
            input.y = AMotionEvent_getY(event, i);
        }
        const int32_t action = AMotionEvent_getAction(event);
        const int32_t index = (action & AMOTION_EVENT_ACTION_POINTER_INDEX_MASK) >> AMOTION_EVENT_ACTION_POINTER_INDEX_SHIFT;
        switch (action & AMOTION_EVENT_ACTION_MASK) {
            case AMOTION_EVENT_ACTION_DOWN:
                input.down = input.tapped = 1;
                input.start_x = input.x;
                input.start_y = input.y;
                break;
            case AMOTION_EVENT_ACTION_POINTER_UP:
                if (AMotionEvent_getPointerId(event, index) == 0) input.down = 0;
                break;
            case AMOTION_EVENT_ACTION_UP:
            case AMOTION_EVENT_ACTION_CANCEL: input.down = 0; break;
        }
    }
    return raylib_input(app, event);
}

/// Nach InitWindow aufrufen
void cs_init(void) {
    struct android_app *app = GetAndroidApp();
    // Nimmt Android das Fenster noch waehrend des Starts weg (Sperrbildschirm, anderes Programm davor),
    // haengt raylib den OpenGL-Kontext ab. Ohne ihn lassen sich keine Shader laden, also erst warten.
    while (eglGetCurrentContext() == EGL_NO_CONTEXT && !app->destroyRequested) {
        struct android_poll_source *source = NULL;
        if (ALooper_pollOnce(-1, NULL, NULL, (void **)&source) >= 0 && source) source->process(app, source);
    }
    raylib_input = app->onInputEvent;
    app->onInputEvent = on_input;
}

void cs_pointer(float out[4]) {
    out[0] = input.tapped ? input.start_x : input.x;
    out[1] = input.tapped ? input.start_y : input.y;
    out[2] = input.down || input.tapped;
    out[3] = 1;
    input.tapped = 0;
}

int cs_back(void) {
    const int back = input.back;
    input.back = 0;
    return back;
}

/// App in den Hintergrund legen, wie die Home-Taste
void cs_leave(void) {
    ANativeActivity *activity = GetAndroidApp()->activity;
    JNIEnv *env = NULL;
    if ((*activity->vm)->AttachCurrentThread(activity->vm, &env, NULL) != JNI_OK) return;
    jclass class = (*env)->GetObjectClass(env, activity->clazz);
    jmethodID move = (*env)->GetMethodID(env, class, "moveTaskToBack", "(Z)Z");
    if (move) (*env)->CallBooleanMethod(env, activity->clazz, move, JNI_TRUE);
    if ((*env)->ExceptionCheck(env)) (*env)->ExceptionClear(env);
    (*activity->vm)->DetachCurrentThread(activity->vm);
}

/// Kurzes Brummen
void cs_vibrate(int ms) {
    ANativeActivity *activity = GetAndroidApp()->activity;
    JNIEnv *env = NULL;
    if ((*activity->vm)->AttachCurrentThread(activity->vm, &env, NULL) != JNI_OK) return;
    jclass class = (*env)->GetObjectClass(env, activity->clazz);
    jmethodID buzz = (*env)->GetMethodID(env, class, "buzz", "(I)V");
    if (buzz) (*env)->CallVoidMethod(env, activity->clazz, buzz, ms);
    if ((*env)->ExceptionCheck(env)) (*env)->ExceptionClear(env);
    (*activity->vm)->DetachCurrentThread(activity->vm);
}

static FILE *open_save(const char *key, size_t key_len, const char *mode) {
    char path[512];
    const int n = snprintf(path, sizeof path, "%s/%.*s", GetAndroidApp()->activity->internalDataPath, (int)key_len, key);
    return n > 0 && (size_t)n < sizeof path ? fopen(path, mode) : NULL;
}

void cs_save(const char *key, size_t key_len, const char *data, size_t len) {
    FILE *f = open_save(key, key_len, "wb");
    if (!f) return;
    fwrite(data, 1, len, f);
    fclose(f);
}

size_t cs_load(const char *key, size_t key_len, char *buf, size_t max) {
    FILE *f = open_save(key, key_len, "rb");
    if (!f) return 0;
    const size_t n = fread(buf, 1, max, f);
    fclose(f);
    return n;
}

void cs_log(const char *text) { __android_log_write(ANDROID_LOG_INFO, "cubescape", text); }

/// raylib fragt immer nach OpenGL ES 2, auch wenn es fuer ES 3 gebaut ist. Die meisten Handys geben
/// trotzdem ES 3 zurueck, verlassen kann man sich darauf nicht. Deshalb landet der Aufruf hier.
EGLContext eglCreateContext(EGLDisplay display, EGLConfig config, EGLContext share, const EGLint *attributes) {
    (void)attributes;
    static const EGLint es3[] = { EGL_CONTEXT_CLIENT_VERSION, 3, EGL_NONE };
    EGLContext (*real)(EGLDisplay, EGLConfig, EGLContext, const EGLint *) = dlsym(dlopen("libEGL.so", RTLD_NOW), "eglCreateContext");
    return real(display, config, share, es3);
}
