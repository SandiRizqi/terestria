/*
 * Uji mesin Phone RTK di host Linux: caster ber-GGA (mis. InaCORS) harus mulai
 * mengirim koreksi walau mesin belum punya solusi posisi. Menyertakan
 * rtk_engine.c asli dengan JNIEnv tiruan. Jalankan: run.sh
 */
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>
#include "../../main/cpp/rtk_engine.c"

static const char *s_utf(JNIEnv *e, jstring s, jboolean *c) { return (const char *)s; }
static void s_rel(JNIEnv *e, jstring s, const char *c) {}

int main(int argc, char **argv) {
    struct JNINativeInterface fn;
    const struct JNINativeInterface *pfn = &fn;
    JNIEnv *env = (JNIEnv *)&pfn;
    int i, withPos = argc > 2 && atoi(argv[2]);
    char msg[MAXSTRMSG] = "";
    memset(&fn, 0, sizeof(fn));
    fn.GetStringUTFChars = s_utf;
    fn.ReleaseStringUTFChars = s_rel;
    JFN(open)(env, NULL, (jstring)argv[1], 15.0, JNI_TRUE);
#ifdef HAS_APPROX
    if (withPos) JFN(setApproxPosition)(env, NULL, -2.53, 112.94, 50.0);
#endif
    if (argc > 3) JFN(recordBase)(env, NULL, (jstring)argv[3]);
    for (i = 0; i < 80 && norm(E.rtk.rb, 3) == 0.0; i++) { JFN(poll)(env, NULL); usleep(100000); }
    strstat(&E.base, msg);
    printf("bytes=%lld base=%d msg=%s\n", E.bytes, norm(E.rtk.rb, 3) > 0, msg);
    i = norm(E.rtk.rb, 3) > 0.0;
    JFN(close)(env, NULL);
    return i ? 0 : 1;
}
