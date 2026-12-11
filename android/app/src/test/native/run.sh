#!/usr/bin/env bash
# Jalankan di Linux/WSL: bash android/app/src/test/native/run.sh [path ke jni.h]
set -euo pipefail
cd "$(dirname "$0")"
CPP=../../main/cpp
OUT=$(mktemp -d); trap 'kill $PID 2>/dev/null || true; rm -rf "$OUT"' EXIT
JNI=${1:-${JNI_INCLUDE:-}}
grep -q setApproxPosition $CPP/rtk_engine.c && DEF=-DHAS_APPROX || DEF=
build() {
  gcc -std=gnu99 -w -O1 $DEF -DENAGLO -DENAQZS -DENACMP -DENAGAL -DENAIRN -DNFREQ=3 -DNEXOBS=3 -DSVR_REUSEADDR \
    -I"$JNI" -I$CPP/rtklib -I$CPP "$1" $CPP/rtklib/*.c $CPP/rtklib/rcv/*.c -o "$2" -lm -lpthread
}
build engine_gga_test.c "$OUT/t"
build engine_base_test.c "$OUT/b"
build engine_solution_test.c "$OUT/s"
python3 fake_caster.py 12555 & PID=$!
sleep 0.5
fail=0
echo "== HP murah + base RTCM: posisi dan diagnosa"
"$OUT/s" && echo PASS || { echo FAIL; fail=1; }
echo "== stasiun base berganti di tengah aliran"
"$OUT/b" && echo PASS || { echo FAIL; fail=1; }
echo "== caster butuh GGA, posisi HP diketahui, belum ada solusi"
"$OUT/t" 'rover:pa#ss@127.0.0.1:12555/Nearest-rtcm3' 1 "$OUT/base.rtcm3" && echo PASS || { echo FAIL; fail=1; }
echo "== koreksi direkam apa adanya (pesan RTCM3 1005 utuh)"
od -An -v -tx1 "$OUT/base.rtcm3" | tr -d " \n" | grep -q d300133ed && echo PASS || { echo FAIL; fail=1; }
echo "== password salah: pesan 401 sampai ke aplikasi"
"$OUT/t" 'rover:salah@127.0.0.1:12555/Nearest-rtcm3' 1 | tee "$OUT/o" || true
grep -q 401 "$OUT/o" && echo PASS || { echo FAIL; fail=1; }
exit $fail
