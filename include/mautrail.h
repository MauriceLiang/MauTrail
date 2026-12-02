#ifndef MAUTRAIL_H
#define MAUTRAIL_H
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
typedef struct MtEngine MtEngine;
/* Logical desktop points on macOS; physical pixels on Windows. All times are monotonic seconds. */
typedef struct {
    uint32_t preset, enabled, trigger, rgb;
    float duration, width, opacity, glow, emission;
    uint32_t particles;
} MtConfig;
typedef struct {
    int32_t x, y;
    uint32_t width, height;
    /* Premultiplied BGRA, tightly packed, top-down. Valid until the next engine call. */
    const uint8_t *pixels;
} MtFrame;
MtEngine *mt_create(void);
void mt_destroy(MtEngine *engine);
MtConfig mt_preset(uint32_t preset);
void mt_configure(MtEngine *engine, MtConfig config);
void mt_clear(MtEngine *engine);
void mt_move(MtEngine *engine, double time, float x, float y);
int32_t mt_render(MtEngine *engine, double time, MtFrame *frame);
int32_t mt_alive(const MtEngine *engine, double time);
#ifdef __cplusplus
}
#endif
#endif
