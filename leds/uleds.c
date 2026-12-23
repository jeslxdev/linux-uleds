// SPDX-License-Identifier: GPL-2.0-only
#include <errno.h>
#include <fcntl.h>
#include <linux/uleds.h>
#include <poll.h>
#include <stdbool.h>
#include <stdio.h>
#include <string.h>
#include <sys/epoll.h>
#include <unistd.h>

#include "../kselftest.h"

static bool initial_brightness(bool watch_first)
{
	struct uleds_user_dev led = { .max_brightness = 100 };
	struct epoll_event ev = { .events = EPOLLIN };
	struct pollfd pfd = { .events = POLLIN };
	int fd, epfd, ready, value = -1;
	bool ok = false;

	fd = open("/dev/uleds", O_RDWR | O_NONBLOCK | O_CLOEXEC);
	if (fd < 0) {
		if (errno == ENOENT || errno == EACCES || errno == EPERM)
			ksft_exit_skip("/dev/uleds unavailable: %s\n", strerror(errno));
		ksft_exit_fail_perror("open /dev/uleds");
	}

	epfd = epoll_create1(EPOLL_CLOEXEC);
	if (epfd < 0)
		ksft_exit_fail_perror("epoll_create1");

	snprintf(led.name, sizeof(led.name), "uleds-%d::test", getpid());
	ev.data.fd = fd;
	pfd.fd = fd;
	if (watch_first) {
		if (epoll_ctl(epfd, EPOLL_CTL_ADD, fd, &ev))
			ksft_exit_fail_perror("epoll_ctl before write");
		if (epoll_wait(epfd, &ev, 1, 0) != 0) {
			ksft_print_msg("Unexpected event before registration\n");
			goto out;
		}
	}

	if (write(fd, &led, sizeof(led)) != sizeof(led))
		ksft_exit_fail_perror("register LED");

	if (!watch_first && epoll_ctl(epfd, EPOLL_CTL_ADD, fd, &ev))
		ksft_exit_fail_perror("epoll_ctl after write");

	/* Registration is synchronous. No other brightness change is needed. */
	ready = epoll_wait(epfd, &ev, 1, 0);
	if (ready < 0)
		ksft_exit_fail_perror("epoll_wait");
	if (ready && (!(ev.events & EPOLLIN) || ev.data.fd != fd)) {
		ksft_print_msg("Wrong event or descriptor\n");
		goto out;
	}
	if (poll(&pfd, 1, 0) != 1 || !(pfd.revents & POLLIN)) {
		ksft_print_msg("poll did not see initial brightness\n");
		goto out;
	}
	if (read(fd, &value, sizeof(value)) != sizeof(value) || value != 0) {
		ksft_print_msg("Expected initial brightness 0, got %d\n", value);
		goto out;
	}
	if (epoll_wait(epfd, &ev, 1, 0) != 0 ||
	    read(fd, &value, sizeof(value)) != -1 || errno != EAGAIN) {
		ksft_print_msg("Initial brightness was not consumed once\n");
		goto out;
	}
	if (!ready) {
		ksft_print_msg("poll and read succeeded but epoll missed registration\n");
		goto out;
	}
	ok = true;
out:
	close(epfd);
	close(fd);
	return ok;
}

int main(void)
{
	ksft_print_header();
	ksft_set_plan(2);
	ksft_test_result(initial_brightness(false), "watch after registration\n");
	ksft_test_result(initial_brightness(true), "watch before registration\n");
	ksft_finished();
}
