#!/usr/bin/env bash
cd "$(dirname "$0")"
exec dufs / -p 8081 --bind 0.0.0.0 --allow-all --assets dist
