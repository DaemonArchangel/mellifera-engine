#include <switch.h>
#include <stdio.h>
#include <stdint.h>
#include <string.h>
#include <errno.h>
#include <time.h>
#include <pthread.h>
#include <sys/stat.h>
#include <sys/socket.h>
#include <netinet/in.h>
#include <arpa/inet.h>
#include <unistd.h>

#ifndef XOF_REVISION
#define XOF_REVISION "unknown"
#endif

static FILE *logfile;
static unsigned failures;
static void report(const char *name, int ok) {
    printf("%s: %s\n", ok ? "PASS" : "FAIL", name);
    if (logfile) { fprintf(logfile, "%s: %s\n", ok ? "PASS" : "FAIL", name); fflush(logfile); }
    if (!ok) ++failures;
}
static void *worker(void *arg) { *(int *)arg = 42; return NULL; }

int main(void) {
    consoleInit(NULL);
    padConfigureInput(1, HidNpadStyleSet_NpadStandard);
    PadState pad;
    padInitializeDefault(&pad);
    mkdir("sdmc:/switch/mellifera-engine-probe", 0777);
    logfile = fopen("sdmc:/switch/mellifera-engine-probe/mellifera-engine-probe.log", "w");
    printf("Mellifera Engine platform probe / %s\n", XOF_REVISION);
    if (logfile) fprintf(logfile, "Mellifera Engine platform probe / %s\n", XOF_REVISION);
    report("SD log open", logfile != NULL);
    report("64-bit pointers", sizeof(void *) == 8);
    const char *path = "sdmc:/switch/mellifera-engine-probe/.probe.tmp";
    FILE *f = fopen(path, "wb");
    int fileok = 0;
    if (f) {
        int written = fwrite("XOF", 1, 3, f) == 3;
        int closed = fclose(f) == 0;
        if (written && closed && (f = fopen(path, "rb"))) {
            char buf[3];
            fileok = fread(buf, 1, sizeof(buf), f) == sizeof(buf) && !memcmp(buf, "XOF", 3);
            fclose(f);
        }
        remove(path);
    }
    report("SD file round trip", fileok);
    struct timespec a, b;
    int timerok = clock_gettime(CLOCK_MONOTONIC, &a) == 0;
    svcSleepThread(20000000);
    timerok = timerok && clock_gettime(CLOCK_MONOTONIC, &b) == 0;
    report("monotonic clock", timerok && (b.tv_sec > a.tv_sec || (b.tv_sec == a.tv_sec && b.tv_nsec > a.tv_nsec)));
    pthread_t thread;
    int result = 0;
    int started = pthread_create(&thread, NULL, worker, &result) == 0;
    int joined = started && pthread_join(thread, NULL) == 0;
    report("pthread create/join", joined && result == 42);
    Result rc = socketInitializeDefault();
    printf("socket init result: 0x%08x\n", (unsigned)rc);
    if (logfile) fprintf(logfile, "socket init result: 0x%08x\n", (unsigned)rc);
    report("BSD socket service", R_SUCCEEDED(rc));
    if (R_SUCCEEDED(rc)) {
        int fd = socket(AF_INET, SOCK_DGRAM, 0);
        struct sockaddr_in address = {0};
        address.sin_family = AF_INET;
        address.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
        int bound = fd >= 0 && bind(fd, (struct sockaddr *)&address, sizeof(address)) == 0;
        if (!bound) {
            printf("socket/bind errno: %d\n", errno);
            if (logfile) fprintf(logfile, "socket/bind errno: %d\n", errno);
        }
        report("UDP loopback bind", bound);
        if (fd >= 0) close(fd);
        socketExit();
    } else report("UDP loopback bind", 0);
    printf("\n%u failure(s). Press A to test input, + to exit.\n", failures);
    if (logfile) { fprintf(logfile, "Core failures: %u\n", failures); fflush(logfile); }
    int input = 0;
    while (appletMainLoop()) {
        padUpdate(&pad);
        u64 keys = padGetButtonsDown(&pad);
        if (!input && (keys & HidNpadButton_A)) {
            input = 1;
            report("A button input", 1);
        }
        if (keys & HidNpadButton_Plus) break;
        consoleUpdate(NULL);
    }
    if (!input) {
        printf("NOT TESTED: A button input\n");
        if (logfile) fprintf(logfile, "NOT TESTED: A button input\n");
    }
    if (logfile) { fprintf(logfile, "Exit requested; failures: %u\n", failures); fclose(logfile); }
    consoleExit(NULL);
    return 0;
}
