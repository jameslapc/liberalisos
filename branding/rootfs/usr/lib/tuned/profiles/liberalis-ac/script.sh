#!/bin/sh
# TuneD [script] hook for liberalis-ac: TuneD calls it with start/stop.
exec /usr/libexec/liberalis/liberalis-tuned-devices ac "$@"
