/* Loud speaker: makes quiet sound louder without ever cutting a peak.
   1. bass below 170 Hz, which small speakers only rattle with, is taken out;
   2. a slow leveller adds up to "Boost" dB, less when the sound is already loud;
   3. a limiter looks 5 ms ahead and turns down smoothly before each peak, so it never has to clip. */
#include <math.h>
#include <stdlib.h>
#include <string.h>
#define L 240                     /* 5 ms at 48 kHz */
typedef struct { float *p[7]; float fs, hz[2][4], d[2][L], need[L], win[L]; int at; double sum; float mean, lift, hold; int q[L + 1], qh, qt; long n; float qv[L + 1]; float b0, b1, b2, a1, a2; } T;
static void clear(T *t) { memset(t->hz, 0, sizeof t->hz); memset(t->d, 0, sizeof t->d); for (int i = 0; i < L; i++) t->win[i] = 1; t->sum = L; t->at = t->qh = t->qt = 0; t->n = 0; t->mean = 1e-4f; t->lift = 1; t->hold = 1; }
static void *make(const void *d, unsigned long rate) {
  T *t = calloc(1, sizeof *t); if (!t) return 0; t->fs = rate; float w = 2 * M_PI * 170 / rate, a = sinf(w) / 1.4142f, c = cosf(w), a0 = 1 + a;
  t->b0 = (1 + c) / 2 / a0; t->b1 = -(1 + c) / a0; t->b2 = t->b0; t->a1 = -2 * c / a0; t->a2 = (1 - a) / a0; clear(t); return t; }
static void port(void *h, unsigned long i, float *p) { ((T *)h)->p[i] = p; }
static void start(void *h) { clear(h); }
static void run(void *h, unsigned long n) {
  T *t = h; float boost = powf(10, *t->p[4] / 20), top = powf(10, *t->p[5] / 20), aim = powf(10, *t->p[6] / 20);
  float km = 1 - expf(-1 / (.25f * t->fs)), up = 1 - expf(-1 / (.8f * t->fs)), down = 1 - expf(-1 / (.06f * t->fs)), rel = 1 - expf(-1 / (.12f * t->fs));
  for (unsigned long i = 0; i < n; i++) {
    float x[2];
    for (int c = 0; c < 2; c++) { float v = t->p[c][i], *z = t->hz[c]; if (!(fabsf(v) < 16)) v = 0;      /* never lets a broken value through */
      float o = t->b0 * v + t->b1 * z[0] + t->b2 * z[1] - t->a1 * z[2] - t->a2 * z[3]; if (fabsf(o) < 1e-15f) o = 0; z[1] = z[0]; z[0] = v; z[3] = z[2]; z[2] = o; x[c] = o; }
    float e = .5f * (x[0] * x[0] + x[1] * x[1]); t->mean += km * (e - t->mean); float r = sqrtf(t->mean), g = r * boost > aim ? aim / r : boost; if (g < 1) g = 1;
    t->lift += (g > t->lift ? up : down) * (g - t->lift); x[0] *= t->lift; x[1] *= t->lift;
    float m = fabsf(x[0]) > fabsf(x[1]) ? fabsf(x[0]) : fabsf(x[1]), need = m > top ? top / m : 1;
    /* lowest need within the next 5 ms, kept in a queue */
    while (t->qh != t->qt) { int k = (t->qt + L) % (L + 1); if (t->qv[k] >= need) t->qt = k; else break; }
    t->q[t->qt] = (int)(t->n % 1000000); t->qv[t->qt] = need; t->qt = (t->qt + 1) % (L + 1);
    while (((int)(t->n % 1000000) - t->q[t->qh] + 1000000) % 1000000 >= L) t->qh = (t->qh + 1) % (L + 1);
    float low = t->qv[t->qh]; t->hold = low < t->hold ? low : t->hold + rel * (low - t->hold); if (t->hold > low) t->hold = low;
    /* averaged over the same 5 ms: a smooth slope that is always down in time */
    t->sum += t->hold - t->win[t->at]; t->win[t->at] = t->hold; float gain = (float)(t->sum / L);
    for (int c = 0; c < 2; c++) { float o = t->d[c][t->at]; t->d[c][t->at] = x[c]; t->p[2 + c][i] = o * gain; }
    if (++t->at == L) { t->at = 0; double s = 0; for (int k = 0; k < L; k++) s += t->win[k]; t->sum = s; }
    t->n++; } }
static void done(void *h) { free(h); }
typedef struct { int d; float lo, hi; } Hint;
typedef struct { unsigned long id; const char *label; int prop; const char *name, *maker, *cop; unsigned long n; const int *pd; const char *const *pn; const Hint *h; void *data;
  void *(*make)(const void *, unsigned long); void (*port)(void *, unsigned long, float *); void (*start)(void *); void (*run)(void *, unsigned long); void (*add)(void *, unsigned long); void (*gain)(void *, float); void (*stop)(void *); void (*done)(void *); } Desc;
static const int pd[] = {9, 9, 10, 10, 5, 5, 5}; static const char *const pn[] = {"In L", "In R", "Out L", "Out R", "Boost", "Top", "Aim"};
static const Hint hi[] = {{0}, {0}, {0}, {0}, {3, 0, 18}, {3, -12, 0}, {3, -30, 0}};
static const Desc desc = {7301, "switchLoud", 4, "Loud speaker without clipping", "Switch home", "None", 7, pd, pn, hi, 0, make, port, start, run, 0, 0, 0, done};
__attribute__((visibility("default"))) const Desc *ladspa_descriptor(unsigned long i) { return i ? 0 : &desc; }
#ifdef TEST
void test(float *l, float *r, float *ol, float *or_, long n, float b, float top, float aim, int block) { T *t = make(0, 48000); port(t, 4, &b); port(t, 5, &top); port(t, 6, &aim); for (long i = 0; i < n; i += block) { port(t, 0, l + i); port(t, 1, r + i); port(t, 2, ol + i); port(t, 3, or_ + i); run(t, n - i < block ? n - i : block); } done(t); }
#endif
