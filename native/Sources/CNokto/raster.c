#include "cnokto.h"
#include <string.h>
#if __ARM_NEON
#include <arm_neon.h>
#endif

static inline uint8_t div255(unsigned v) { v += 128; return (uint8_t)((v + (v >> 8)) >> 8); }

void nokto_fill(uint8_t *dst, size_t stride, int w, int h, uint32_t c) {
  if (w <= 0) return;
  for (int y = 0; y < h; y++, dst += stride) memset_pattern4(dst, &c, (size_t)w * 4);
}

void nokto_mask(uint8_t *dst, size_t stride, const uint8_t *mask, size_t ms, int w, int h, uint32_t c) {
  const uint8_t ch[4] = {(uint8_t)c, (uint8_t)(c >> 8), (uint8_t)(c >> 16), 255}, alpha = (uint8_t)(c >> 24);
  for (int y = 0; y < h; y++, dst += stride, mask += ms) {
    int x = 0;
#if __ARM_NEON
    const uint8x8_t va = vdup_n_u8(alpha);
    for (; x + 8 <= w; x += 8) {
      uint8x8_t m = vld1_u8(mask + x);
      if (vget_lane_u64(vreinterpret_u64_u8(m), 0) == 0) continue;
      if (alpha != 255) { uint16x8_t t = vmull_u8(m, va); m = vraddhn_u16(t, vrshrq_n_u16(t, 8)); }
      uint8x8_t inv = vmvn_u8(m); uint8x8x4_t d = vld4_u8(dst + x * 4);
      for (int k = 0; k < 4; k++) { uint16x8_t t = vmlal_u8(vmull_u8(vdup_n_u8(ch[k]), m), d.val[k], inv); d.val[k] = vraddhn_u16(t, vrshrq_n_u16(t, 8)); }
      vst4_u8(dst + x * 4, d);
    }
#endif
    for (; x < w; x++) if (mask[x]) { unsigned a = div255((unsigned)mask[x] * alpha); uint8_t *p = dst + x * 4; for (int k = 0; k < 4; k++) p[k] = div255(ch[k] * a + p[k] * (255 - a)); }
  }
}

void nokto_picture(uint8_t *dst, size_t stride, const uint8_t *src, size_t ss, int w, int h) {
  for (int y = 0; y < h; y++, dst += stride, src += ss)
    for (int x = 0; x < w; x++) { const uint8_t *s = src + x * 4; uint8_t *p = dst + x * 4; unsigned inv = 255 - s[3]; if (inv == 255) continue; for (int k = 0; k < 4; k++) { unsigned v = s[k] + div255(p[k] * inv); p[k] = v > 255 ? 255 : (uint8_t)v; } }
}
