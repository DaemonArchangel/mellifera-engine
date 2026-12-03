#define SDL_MAIN_HANDLED
#include <SDL.h>
#include <GLES2/gl2.h>
#include <switch.h>
#include <stdio.h>
#include <stdint.h>
#include <stdlib.h>
#include <math.h>
#include <sys/stat.h>

#ifndef XOF_REVISION
#define XOF_REVISION "unknown"
#endif
static FILE *logfile;
static int failures;
static void check(const char *name, int pass) {
    fprintf(logfile, "%s: %s\n", pass ? "PASS" : "FAIL", name);
    fflush(logfile);
    if (!pass) failures++;
}
static void sdl_error(const char *stage) {
    fprintf(logfile, "%s: %s\n", stage, SDL_GetError()); fflush(logfile);
}
int main(void) {
    mkdir("sdmc:/switch/mellifera-engine-av-probe", 0777);
    logfile = fopen("sdmc:/switch/mellifera-engine-av-probe/mellifera-engine-av-probe.log", "w");
    if (!logfile) return 1;
    fprintf(logfile, "Mellifera Engine AV probe / %s\n", XOF_REVISION); fflush(logfile);
    SDL_SetMainReady();
    if (SDL_Init(SDL_INIT_VIDEO | SDL_INIT_AUDIO | SDL_INIT_TIMER) != 0) {
        sdl_error("SDL_Init"); check("SDL initialization", 0); fclose(logfile); return 1;
    }
    check("SDL initialization", 1);
    SDL_GL_SetAttribute(SDL_GL_CONTEXT_PROFILE_MASK, SDL_GL_CONTEXT_PROFILE_ES);
    SDL_GL_SetAttribute(SDL_GL_CONTEXT_MAJOR_VERSION, 2);
    SDL_GL_SetAttribute(SDL_GL_CONTEXT_MINOR_VERSION, 0);
    SDL_GL_SetAttribute(SDL_GL_DOUBLEBUFFER, 1);
    SDL_Window *win = SDL_CreateWindow("Mellifera Engine AV probe", SDL_WINDOWPOS_UNDEFINED,
        SDL_WINDOWPOS_UNDEFINED, 1280, 720, SDL_WINDOW_OPENGL | SDL_WINDOW_FULLSCREEN);
    SDL_GLContext ctx = win ? SDL_GL_CreateContext(win) : NULL;
    check("SDL window", win != NULL);
    check("GLES context", ctx != NULL);
    if (!ctx) { sdl_error("GL startup"); goto cleanup; }
    const char *vendor = (const char *)glGetString(GL_VENDOR);
    const char *renderer = (const char *)glGetString(GL_RENDERER);
    const char *version = (const char *)glGetString(GL_VERSION);
    fprintf(logfile, "GL_VENDOR=%s\nGL_RENDERER=%s\nGL_VERSION=%s\n",
        vendor ? vendor : "(null)", renderer ? renderer : "(null)", version ? version : "(null)");
    check("GL identity", vendor && renderer && version);
    int w = 0, h = 0;
    SDL_GL_GetDrawableSize(win, &w, &h);
    fprintf(logfile, "Drawable=%dx%d\n", w, h);
    check("Drawable dimensions", w > 0 && h > 0);
    glViewport(0, 0, w, h);
    int vsync = SDL_GL_SetSwapInterval(1);
    fprintf(logfile, "Swap interval request result=%d\n", vsync);
    SDL_AudioSpec want = {0}, have = {0};
    want.freq = 48000; want.format = AUDIO_S16SYS; want.channels = 2; want.samples = 1024;
    SDL_AudioDeviceID dev = SDL_OpenAudioDevice(NULL, 0, &want, &have, 0);
    check("Audio device open", dev != 0);
    int queued = 0;
    if (dev) {
        fprintf(logfile, "Audio=%d Hz, %u channels, format=0x%x\n", have.freq, have.channels, have.format);
        size_t samples = (size_t)have.freq * 2;
        int16_t *pcm = malloc(samples * 2 * sizeof(*pcm));
        if (pcm) {
            for (size_t i = 0; i < samples; ++i) {
                double t = (double)i / have.freq;
                double envelope = fmin(1.0, fmin(t * 20.0, (2.0-t)*20.0));
                int16_t v = (int16_t)(3000 * envelope * sin(6.283185307179586 * 440 * t));
                pcm[i*2] = pcm[i*2+1] = v;
            }
            queued = SDL_QueueAudio(dev, pcm, samples * 2 * sizeof(*pcm)) == 0;
            free(pcm);
        }
        check("Audio queue", queued);
        SDL_PauseAudioDevice(dev, 0);
    } else check("Audio queue", 0);
    uint64_t start = SDL_GetPerformanceCounter(), last = start, freq = SDL_GetPerformanceFrequency();
    unsigned frames = 0, seen = 0, read_ok = 0; int quit = 0;
    double max_ms = 0, sum_ms = 0;
    while (appletMainLoop() && !quit) {
        SDL_Event e;
        while (SDL_PollEvent(&e)) if (e.type == SDL_QUIT) quit = 1;
        double secs = (double)(SDL_GetPerformanceCounter()-start)/freq;
        if (secs >= 6.0) break;
        unsigned phase = secs < 3.0 ? 0 : 1;
        glClearColor(phase ? 0.f : 1.f, phase ? 1.f : 0.f, 0.f, 1.f);
        glClear(GL_COLOR_BUFFER_BIT);
        if (!(seen & (1u << phase))) {
            unsigned char pixel[4] = {0};
            glReadPixels(w/2, h/2, 1, 1, GL_RGBA, GL_UNSIGNED_BYTE, pixel);
            int ok = pixel[phase] >= 240 && pixel[1-phase] <= 15 && pixel[2] <= 15 && glGetError() == GL_NO_ERROR;
            fprintf(logfile, "Phase %u RGBA=%u,%u,%u,%u\n", phase, pixel[0], pixel[1], pixel[2], pixel[3]);
            check(phase ? "Green framebuffer readback" : "Red framebuffer readback", ok);
            seen |= 1u << phase; if (ok) read_ok |= 1u << phase;
        }
        SDL_GL_SwapWindow(win);
        uint64_t now = SDL_GetPerformanceCounter();
        double ms = (double)(now-last)*1000.0/freq;
        sum_ms += ms; if (ms > max_ms) max_ms = ms; last = now; ++frames;
    }
    check("Both color phases", seen == 3 && read_ok == 3);
    check("Frame presentation loop", frames > 1);
    fprintf(logfile, "Frames=%u mean_frame_ms=%.3f max_frame_ms=%.3f\n", frames, frames ? sum_ms/frames : 0, max_ms);
    check("Audio queue drained", dev && queued && SDL_GetQueuedAudioSize(dev) == 0);
    if (dev) SDL_CloseAudioDevice(dev);
cleanup:
    if (ctx) SDL_GL_DeleteContext(ctx);
    if (win) SDL_DestroyWindow(win);
    SDL_Quit();
    fprintf(logfile, "Exit; failures=%d\n", failures);
    fclose(logfile);
    return failures ? 1 : 0;
}
