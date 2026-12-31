#!/bin/sh
# TuneD [script] hook for liberalis-battery: TuneD calls it with start/stop.
exec /usr/libexec/liberalis/liberalis-tuned-devices battery "$@"
