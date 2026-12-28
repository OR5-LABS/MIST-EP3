// Random programs on several harts: check <first seed> <seeds> <instructions per hart>
//
// The harts of MIST-EP3 share one memory port. Every access on it is replayed, in the order of the port, on one golden
// memory; every retired instruction is compared with a model of its hart. A store may retire before its access: its address,
// data and byte enables are then expected in the order of the program. So each run must be sequentially consistent (stronger
// than RVWMO). From the read of an atomic to its write, and from the decision of an SC to its write, no other hart may use the
// port. An SC may succeed only if no other hart has written the word since the LR. A misaligned access is two steps. No request
// may wait longer than 8 (NH - 1) cycles, the time of an atomic of every other hart. NH is the number of harts.
#include "Vdut.h"
#include "Vdut___024root.h"
#include "verilated.h"
#include <cstdio>
#include <cstdint>
#include <cstring>
#include <deque>
#include <map>
#include <vector>
#include <random>
#include <string>
#ifndef NH
#define NH 4
#endif
typedef uint32_t u; typedef int32_t s; typedef uint64_t U; typedef int64_t S;
static u imem[8192], gold[8192]; static std::map<std::string, U> seen;
static u sx(u v, int n) { return (u)((s)(v << (32 - n)) >> (32 - n)); }
static u alu(u f3, bool alt, u a, u b) { switch (f3) { case 0: return alt ? a - b : a + b; case 1: return a << (b & 31); case 2: return (s)a < (s)b; case 3: return a < b; case 4: return a ^ b; case 5: return alt ? (u)((s)a >> (b & 31)) : a >> (b & 31); case 6: return a | b; default: return a & b; } }
static u muldiv(u f3, u a, u b) { switch (f3) { case 0: return a * b; case 1: return (U)((S)(s)a * (S)(s)b) >> 32; case 2: return (U)((S)(s)a * (S)(U)b) >> 32; case 3: return (U)a * b >> 32; case 4: return !b ? ~0u : a == 1u << 31 && b == ~0u ? a : (u)((s)a / (s)b); case 5: return b ? a / b : ~0u; case 6: return !b ? a : a == 1u << 31 && b == ~0u ? 0 : (u)((s)a % (s)b); default: return b ? a % b : a; } }
static u amo(u f, u d, u y) { switch (f) { case 1: return y; case 0: return d + y; case 4: return d ^ y; case 12: return d & y; case 8: return d | y; case 16: return (s)d < (s)y ? d : y; case 20: return (s)d > (s)y ? d : y; case 24: return d < y ? d : y; default: return d > y ? d : y; } }
struct Beat { u a, v, m; };
struct Hart { u x[32], pc; int beat; u w0, w1, val; bool rok, sure, atom;   // rok: an SC may succeed; sure: it must (no store of this hart since the LR); atom: between the read and the write of an atomic
   u raddr; U n; std::deque<Beat> q; } H[NH];                               // q: writes of retired instructions that the port has not seen
static u ix(u a) { return a >> 2 & 8191; }
static void put(int h, const Beat &b) { u &w = gold[ix(b.a)]; w = (w & ~b.m) | (b.v & b.m); for (int i = 0; i < NH; i++) if (i != h && H[i].rok && H[i].raddr == ix(b.a)) { H[i].rok = 0; seen["reservation lost to a write of another hart"]++; } }
static std::vector<Beat> beats(const Hart &c) { u i = imem[c.pc >> 2 & 8191], y = c.x[i >> 20 & 31], a = c.x[i >> 15 & 31] + sx((i >> 25) << 5 | (i >> 7 & 31), 12), n = 1 << (i >> 12 & 3), sh = 8 * (a & 3);   // of the store at pc
  U m = (n == 4 ? 0xffffffffull : (1ull << 8 * n) - 1) << sh, v = (U)y << sh; std::vector<Beat> r{{a & ~3u, (u)v, (u)m}}; if (m >> 32) r.push_back({(a & ~3u) + 4, (u)(v >> 32), (u)(m >> 32)}); return r; }
int main(int ac, char **av) { int s0 = atoi(av[1]), cnt = atoi(av[2]), N = atoi(av[3]); U tot = 0, cyc = 0; int longest = 0;
  for (int sd = s0; sd < s0 + cnt; sd++) { std::mt19937 g(sd); auto R = [&](u k) { return g() % k; }; for (auto &c : H) c = Hart(); for (u &w : gold) w = g(); for (u &w : imem) w = 0x13;
    // x8: shared words, x9: a second pointer into them, x10..x15 data, x7 loop counter
    int words = 1 + R(4), mix = R(4); u p = 0; imem[p++] = 0x0000428b;                                                   // MHART x5
    imem[p++] = 0x00b29293; imem[p++] = 0x10028067;                                                                  // slli x5,x5,11; jr 256(x5)
    for (int h = 0; h < NH; h++) { p = (256 + 2048 * h) / 4; u lim = p + 480, e = [&](u i) { imem[p++] = i; return 0u; }(0x80000437 | 0); (void)e; auto w = [&](u i) { imem[p++] = i; }; w(R(words) * 4 << 20 | 8 << 15 | 9 << 7 | 0x13); for (u r = 10; r < 16; r++) w((g() & 0xfff) << 20 | r << 7 | 0x13); u top = p;
      auto rd = [&] { return 10 + R(6); }; auto of = [&] { return R(words) * 4; };
      while (p < lim) { u k = R(mix == 0 ? 6 : mix == 1 ? 10 : 16); if (R(6) == 0) w(R(2) ? 0x13 : 0x02c5c5b3 | 0); switch (k) {
        case 0: case 1: { static const u f[] = {0, 1, 4, 8, 12, 16, 20, 24, 28}; w(f[R(9)] << 27 | R(4) << 25 | rd() << 20 | (R(3) ? 8 : 9) << 15 | 2 << 12 | rd() << 7 | 0x2f); break; }
        case 2: w(R(3) << 12 | rd() << 20 | (R(3) ? 8 : 9) << 15 | rd() << 7 | 0x0b); break;                             // MTAS, MSWAP, MADD
        case 3: { u a = R(3) ? 8 : 9, d = rd(); w(2 << 27 | a << 15 | 2 << 12 | d << 7 | 0x2f); u m = R(4); while (m--) w(1 << 20 | d << 15 | d << 7 | 0x13); if (R(6) == 0) w(rd() << 20 | 8 << 15 | R(3) << 12 | 0x23); w(3 << 27 | d << 20 | (R(8) ? a : 8) << 15 | 2 << 12 | rd() << 7 | 0x2f); break; }
        case 4: { u a = R(3) ? 8 : 9, d = rd(); w(3 << 12 | a << 15 | d << 7 | 0x0b); if (R(2)) w(1 << 20 | d << 15 | d << 7 | 0x13); if (R(8) == 0) w(rd() << 20 | 8 << 15 | 2 << 12 | 0x23); w(5 << 12 | d << 20 | (R(8) ? a : 8) << 15 | rd() << 7 | 0x0b); break; }
        case 5: { u d = rd(); w(2 << 27 | 8 << 15 | 2 << 12 | d << 7 | 0x2f); w((R(2) ? 5u << 12 | 0x0b : 3u << 27 | 2 << 12 | 0x2f) | d << 20 | 8 << 15 | rd() << 7); break; }   // the pairs mixed
        case 6: case 7: w(of() << 20 | 8 << 15 | 2 << 12 | rd() << 7 | 3); break; case 8: { u o = of(); w(rd() << 20 | 8 << 15 | 2 << 12 | (o & 31) << 7 | 0x23); break; }
        case 9: { u o = of() + R(4), f = R(3); w(rd() << 20 | 8 << 15 | f << 12 | (o & 31) << 7 | 0x23); break; } case 10: { static const u f[] = {0, 1, 2, 4, 5}; w((of() + R(4)) << 20 | 8 << 15 | f[R(5)] << 12 | rd() << 7 | 3); break; }
        case 11: w((R(2) ? 0 : 0x20u << 25) | rd() << 20 | rd() << 15 | (R(2) ? 0 : 5) << 12 | rd() << 7 | 0x33); break; case 12: w(1u << 25 | rd() << 20 | rd() << 15 | R(8) << 12 | rd() << 7 | 0x33); break; case 13: w((g() & 0xfff) << 20 | rd() << 15 | 4 << 12 | rd() << 7 | 0x13); break;
        case 14: w(0x0330000f); break; case 15: w(rd() << 20 | rd() << 15 | R(2) << 12 | 4 << 7 * 1 | 0x63); imem[p - 1] = rd() << 20 | rd() << 15 | R(2) << 12 | 0x463; w(0x13); break; } }
      u o = (top - p) * 4; w((o >> 20 & 1) << 31 | (o >> 1 & 1023) << 21 | (o >> 11 & 1) << 20 | (o >> 12 & 255) << 12 | 0x6f); }
    VerilatedContext cx; Vdut d{&cx}; for (int i = 0; i < 8192; i++) { d.rootp->dut__DOT__s__DOT__imem[i] = imem[i]; d.rootp->dut__DOT__s__DOT__dram[i] = gold[i]; }
    int wait[NH] = {0}, idle = 0; d.rst = 1; d.clk = 0; d.eval(); for (int i = 0; i < 4; i++) { d.clk = 1; d.eval(); d.clk = 0; d.eval(); } d.rst = 0; d.eval();
    auto die = [&](int h, const char *q, u a, u b) { printf("DIFFERENCE seed %d hart %d instruction %lu: %s: core %08x, model %08x; pc %08x instruction %08x\n", sd, h, (unsigned long)H[h].n, q, a, b, H[h].pc, imem[H[h].pc >> 2 & 8191]); return 1; };
    U done = 0; for (U t = 0; done < (U)N * NH; t++, cyc++) {
      // the access on the memory port in this cycle
      for (int h = 0; h < NH; h++) { bool w = d.req >> h & 1; wait[h] = w && !(d.gnt >> h & 1) ? wait[h] + 1 : 0; if (wait[h] > longest) longest = wait[h]; if (wait[h] > 8 * (NH - 1)) return die(h, "waits too long for the memory", wait[h], 8 * (NH - 1)); }
      if (__builtin_popcount(d.gnt) > 1) return die(0, "more than one grant", d.gnt, 0);
      for (int h = 0; h < NH; h++) if (d.gnt >> h & 1) { Hart &c = H[h]; for (int k = 0; k < NH; k++) if (k != h && H[k].atom) return die(h, "access of this hart inside an atomic of another", d.ma, k);
          u i = imem[c.pc >> 2 & 8191], op = i & 127, f3 = i >> 12 & 7, a = c.x[i >> 15 & 31];
          if (d.we) { Beat b; if (!c.q.empty()) { b = c.q.front(); c.q.pop_front(); } else { if (op != 0x23) return die(h, "write of an instruction that has none", d.ma, 0); auto v = beats(c); if (c.beat >= (int)v.size()) return die(h, "one write too many", d.ma, 0); b = v[c.beat++]; }
            u m = 0; for (int k = 0; k < 4; k++) if (d.mb >> k & 1) m |= 255u << 8 * k; if (d.ma != b.a) return die(h, "write address", d.ma, b.a); if (m != b.m) return die(h, "byte enables", m, b.m); if ((d.md ^ b.v) & m) return die(h, "write data", d.md, b.v); put(h, b); c.atom = 0; }
          else { if (!c.q.empty()) return die(h, "read before an earlier write", d.ma, c.q.front().a); u w = gold[ix(d.ma)]; bool at = op == 0x2f || op == 0x0b, lr = op == 0x2f ? i >> 27 == 2 : f3 == 3; if (op == 3) a += sx(i >> 20, 12); else if (!at) return die(h, "read of an instruction that has none", d.ma, 0);
            if (c.beat > 1 || (at && c.beat)) return die(h, "one read too many", d.ma, 0); if (d.ma != (a & ~3u) + 4 * c.beat) return die(h, "read address", d.ma, (a & ~3u) + 4 * c.beat); if (op == 3) { (c.beat ? c.w1 : c.w0) = w; if (c.beat) seen["misaligned load in two steps"]++; }
            else { c.val = w; if (lr) { c.rok = c.sure = 1; c.raddr = ix(a); } else c.atom = 1; } c.beat++; } }
      d.clk = 1; d.eval(); d.clk = 0; d.eval(); bool any = 0;
      for (int h = 0; h < NH; h++) if (d.rv >> h & 1) { any = 1; Hart &c = H[h]; u pc = d.rpc[h]; if (pc != c.pc) return die(h, "pc", pc, c.pc); u i = imem[pc >> 2 & 8191], op = i & 127, f3 = i >> 12 & 7, f7 = i >> 25, r = i >> 7 & 31, f5 = i >> 27, a = c.x[i >> 15 & 31], y = c.x[i >> 20 & 31], n = pc + 4, v = 0; bool we = r;
          switch (op) { case 0x37: v = i & ~0xfffu; break; case 0x13: v = alu(f3, f3 == 5 && f7 == 0x20, a, f3 == 1 || f3 == 5 ? i >> 20 & 31 : sx(i >> 20, 12)); break; case 0x33: v = f7 == 1 ? muldiv(f3, a, y) : alu(f3, f7 == 0x20, a, y); break;
            case 0x6f: v = n; n = pc + sx((i >> 31) << 20 | (i >> 12 & 255) << 12 | (i >> 20 & 1) << 11 | (i >> 21 & 1023) << 1, 21); break; case 0x67: v = n; n = (a + sx(i >> 20, 12)) & ~1u; break;
            case 0x63: we = 0; if ((a == y) == !f3) n = pc + sx((i >> 31) << 12 | (i >> 7 & 1) << 11 | (i >> 25 & 63) << 5 | (i >> 8 & 15) << 1, 13); break; case 0x0f: case 0x23: we = 0; break;
            case 3: { u q = a + sx(i >> 20, 12); U z = ((U)c.w1 << 32 | c.w0) >> 8 * (q & 3); v = f3 == 0 ? sx(z, 8) : f3 == 1 ? sx(z, 16) : f3 == 4 ? z & 255 : f3 == 5 ? z & 65535 : (u)z; break; }
            case 0x0b: case 0x2f: { if (op == 0x0b && f3 == 4) { v = h; break; } if (op == 0x0b) f5 = f3 == 3 ? 2 : f3 == 5 ? 3 : f3 == 2 ? 0 : 1; u nv = op == 0x0b && f3 == 0 ? 1 : y; const char *who = op == 0x0b ? "custom" : "standard";
              if (f5 == 2) { if (!c.beat) return die(h, "LR without a read", 0, 0); v = c.val; }
              else if (f5 == 3) { v = d.rwe >> h & 1 ? d.rval[h] : 2; bool may = c.rok && c.raddr == ix(a), must = may && c.sure; if (!r) { if (must) { c.q.push_back({a & ~3u, y, ~0u}); c.atom = 1; } else if (may) return die(h, "SC to x0: cannot be checked", 0, 0); }
                else { if (v > 1) return die(h, "SC result", v, 1); if (!v && !may) return die(h, "SC succeeds although the reservation is gone", 0, 1); if (v && must) return die(h, "SC fails although the reservation is valid", 1, 0); if (!v) { c.q.push_back({a & ~3u, y, ~0u}); c.atom = 1; } }
                seen[std::string(v ? "SC failed, " : "SC succeeded, ") + who]++; c.rok = 0; }
              else { if (c.beat != 1) return die(h, "atomic without its read", 0, 0); v = c.val; c.q.push_back({a & ~3u, amo(f5, v, nv), ~0u}); c.sure = 0; seen[std::string("AMO, ") + who]++; } break; } }
          if (d.trap >> h & 1) return die(h, "trap", 1, 0);
          if (op == 0x23) { auto b = beats(c); for (size_t k = c.beat; k < b.size(); k++) c.q.push_back(b[k]); c.sure = 0; if (b.size() > 1) seen["misaligned store in two steps"]++; }
          if (we != (bool)(d.rwe >> h & 1)) return die(h, "register write", d.rwe >> h & 1, we); if (we && (d.rval[h] != v)) return die(h, "register value", d.rval[h], v); if (we) c.x[r] = v; c.pc = n; c.beat = 0; c.w1 = 0; c.n++; done++; tot++; }
      idle = any ? 0 : idle + 1; if (idle > 400) return die(0, "no progress", 0, 0);
      if (t % 4096 == 0) for (int h = 0; h < NH; h++) if (t > 40960 && H[h].n * 4 * NH < done) return die(h, "a hart is starved", H[h].n, done / NH); }
    for (int i = 0; i < 8192; i++) if (d.rootp->dut__DOT__s__DOT__dram[i] != gold[i]) { printf("DIFFERENCE seed %d memory %x\n", sd, 4 * i); return 1; } }
  printf("OK %d harts, seeds %d..%d: %lu instructions, %lu cycles, longest wait for the memory %d cycles\n", NH, s0, s0 + cnt - 1, (unsigned long)tot, (unsigned long)cyc, longest); for (auto &x : seen) printf("  %s: %lu\n", x.first.c_str(), (unsigned long)x.second); return 0; }
