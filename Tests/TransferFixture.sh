#!/bin/sh
set -eu
case " $* " in
  *" --socks5-hostname 127.0.0.1:21002 "*) exec /bin/sleep 6 ;;
  *" --socks5-hostname 127.0.0.1:21001 "*) ;;
  *) exit 1 ;;
esac
case "$*" in
  *"https://speed.cloudflare.com/__down?bytes=10000000")
    printf '200 10000000 0.1 1.1' ;;
  *"https://speed.cloudflare.com/__up")
    test "$(/usr/bin/wc -c)" -eq 3000000
    printf '200 3000000 1 3' ;;
  *) exit 2 ;;
esac
