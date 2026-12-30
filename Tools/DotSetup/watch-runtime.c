// Keep the private tunnel tied to the lifetime of the Mac app, including
// forced quit. Its only control channel is the app's pipe. EOF ends the
// runtime. There is no timer, launch agent or shell.
#include <errno.h>
#include <fcntl.h>
#include <mach-o/dyld.h>
#include <limits.h>
#include <signal.h>
#include <spawn.h>
#include <string.h>
#include <sys/event.h>
#include <sys/wait.h>
#include <unistd.h>

extern char **environ;

int main(int argc, char **argv) {
    char path[PATH_MAX];
    uint32_t size = sizeof(path);
    if (argc < 2 || strcmp(argv[1], "run") || _NSGetExecutablePath(path, &size)) return 1;
    char *base = strrchr(path, '/');
    const char sibling[] = "tunnel-client-runtime";
    if (!base || (size_t)(base + 1 - path) + sizeof(sibling) > sizeof(path)) return 1;
    memcpy(base + 1, sibling, sizeof(sibling));
    argv[0] = path;

    posix_spawn_file_actions_t files;
    if (posix_spawn_file_actions_init(&files) ||
        posix_spawn_file_actions_addopen(&files, STDIN_FILENO, "/dev/null", O_RDONLY, 0)) return 1;
    pid_t child;
    int error = posix_spawn(&child, path, &files, NULL, argv, environ);
    posix_spawn_file_actions_destroy(&files);
    if (error) return 2;

    int events = kqueue();
    struct kevent changes[2], event;
    EV_SET(&changes[0], STDIN_FILENO, EVFILT_READ, EV_ADD | EV_ONESHOT, 0, 0, NULL);
    EV_SET(&changes[1], child, EVFILT_PROC, EV_ADD | EV_ONESHOT, NOTE_EXIT, 0, NULL);
    int count;
    do {
        count = kevent(events, changes, 2, &event, 1, NULL);
    } while (count < 0 && errno == EINTR);
    if (count != 1 || (event.flags & EV_ERROR) || event.filter != EVFILT_PROC) {
        // The child is still ours (never reaped), so its PID cannot be reused.
        kill(child, SIGTERM);
        struct timespec timeout = {1, 0};
        if (kevent(events, NULL, 0, &event, 1, &timeout) != 1 || event.filter != EVFILT_PROC)
            kill(child, SIGKILL);
    }
    int status;
    while (waitpid(child, &status, 0) < 0) if (errno != EINTR) return 1;
    return WIFEXITED(status) ? WEXITSTATUS(status) : 1;
}
