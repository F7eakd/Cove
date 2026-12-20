#include <errno.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/event.h>
#include <sys/wait.h>
#include <unistd.h>

// A core exits when the owning app (or the upstream worker) disappears.
// Monitor the kernel's process events so an idle session has no timer.
int main(int argc, char **argv) {
  if (argc < 4 || argv[2][0] != '/')
    return 64;
  pid_t owner = atoi(argv[1]);
  if (owner <= 1)
    return 65;
  int queue = kqueue();
  struct kevent changes[4], event;
  signal(SIGTERM, SIG_IGN);
  signal(SIGINT, SIG_IGN);
  EV_SET(&changes[0], owner, EVFILT_PROC, EV_ADD, NOTE_EXIT, 0, NULL);
  EV_SET(&changes[1], SIGTERM, EVFILT_SIGNAL, EV_ADD, 0, 0, NULL);
  EV_SET(&changes[2], SIGINT, EVFILT_SIGNAL, EV_ADD, 0, 0, NULL);
  if (kevent(queue, changes, 3, NULL, 0, NULL) < 0) {
    perror("monitor");
    return 66;
  }
  pid_t child = fork();
  if (child < 0)
    return 67;
  if (child == 0) {
    close(queue);
    signal(SIGTERM, SIG_DFL);
    signal(SIGINT, SIG_DFL);
    execv(argv[2], argv + 2);
    _exit(68);
  }
  close(STDIN_FILENO);
  EV_SET(&changes[3], child, EVFILT_PROC, EV_ADD, NOTE_EXIT, 0, NULL);
  int status = 0;
  if (kevent(queue, changes + 3, 1, NULL, 0, NULL) == 0) {
    int n;
    do {
      n = kevent(queue, NULL, 0, &event, 1, NULL);
    } while (n < 0 && errno == EINTR);
    if (n == 1 && event.filter == EVFILT_PROC &&
        event.ident == (uintptr_t)child) {
      waitpid(child, &status, 0);
      return WIFEXITED(status) ? WEXITSTATUS(status) : 69;
    }
  }
  kill(child, SIGTERM);
  struct timespec deadline = {5, 0};
  if (kevent(queue, NULL, 0, &event, 1, &deadline) <= 0)
    kill(child, SIGKILL);
  while (waitpid(child, &status, 0) < 0 && errno == EINTR) {
  }
  return 0;
}
