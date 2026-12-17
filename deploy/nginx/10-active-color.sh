#!/bin/sh
# Jeśli wolumen z wyborem koloru jest pusty (pierwsze uruchomienie) – ustaw blue.
mkdir -p /etc/nginx/active
[ -f /etc/nginx/active/active.conf ] || cp /etc/nginx/active-default.conf /etc/nginx/active/active.conf
