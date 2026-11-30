// Keeps the espeak-ng entry points the Dart side looks up with
// DynamicLibrary.process() (lib/src/phonemizer/espeak_ffi.dart) alive.
//
// espeak-ng is vendored as a static archive (Frameworks/espeak-ng.xcframework);
// without a reference the linker would drop its objects, and dead-stripping
// would remove the symbols, so dlsym() could not find them at runtime. The
// `used` array below references each one from this pod's object code.
// Keep it in sync with the lookups in espeak_ffi.dart.

extern void espeak_ng_InitializePath(const char *path);
extern int espeak_ng_Initialize(void *context);
extern int espeak_ng_InitializeOutput(int mode, int bufferLength, const char *device);
extern int espeak_SetVoiceByName(const char *name);
extern const char *espeak_TextToPhonemes(const void **textptr, int textmode, int phonememode);
extern int espeak_Terminate(void);
extern const char *espeak_Info(const char **path_data);
extern const void **espeak_ListVoices(void *voice_spec);

__attribute__((used, visibility("default")))
const void *const kitten_espeak_keep_alive[] = {
    (const void *)&espeak_ng_InitializePath,
    (const void *)&espeak_ng_Initialize,
    (const void *)&espeak_ng_InitializeOutput,
    (const void *)&espeak_SetVoiceByName,
    (const void *)&espeak_TextToPhonemes,
    (const void *)&espeak_Terminate,
    (const void *)&espeak_Info,
    (const void *)&espeak_ListVoices,
};
