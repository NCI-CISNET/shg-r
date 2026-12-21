// CISNET (www.cisnet.cancer.gov)
// Lung Cancer Base Case Group
// Smoking History Simulation Application
// File: rng_per_person.h
// Per-person random number streams (common random numbers).
//
// Person k uses stream n = 4k+s, where s = 0 (initiation), 1 (cessation),
// 2 (mortality), 3 (individual). Each person's draws therefore depend only on
// the seed and k, not on segment layout, thread count, or how many draws other
// people consumed. A scenario change that alters one person's history leaves
// every other person's random numbers unchanged.
//
// PerPersonRngStreamRNG: L'Ecuyer's MRG32k3a, the same recurrence and substream
// jump (A^(2^76)) as RngStream.cpp, implemented with 64-bit integer arithmetic.
// Stream n is substream n of the seed; substreams provably do not overlap.
//
// PerPersonXoshiroRNG: xoshiro256++ (Blackman & Vigna), about twice as fast in
// the full simulation. Stream n starts from SplitMix64 outputs 4n+1..4n+4 of a
// sequence keyed by the seed, so every stream starts from a different state,
// but streams are not proven disjoint the way MRG32k3a substreams are.

#ifndef RNG_PER_PERSON_H
#define RNG_PER_PERSON_H

#include <cstdint>
#include <vector>
#include "rng_strategy.h"

class PerPersonRngStreamRNG : public RNG_Strategy {
    typedef uint64_t Mat[3][3];
    __extension__ typedef unsigned __int128 u128;  // GCC/Clang; __extension__ keeps -Wpedantic quiet
    static constexpr uint64_t M1 = 4294967087ULL, M2 = 4294944443ULL;
    // 2^32 mod M1 and 2^32 mod M2, used to fold 64-bit products.
    static constexpr uint64_t C1 = 209ULL, C2 = 22853ULL;
    static constexpr int kStreams = 4;
    // Draws generated per refill. A person begins a fresh substream for every stream, so the
    // unused tail of a buffer is thrown away. With inverse-CDF sampling most streams need only
    // one or a few draws per person, so a small buffer wastes least. The numbers do not depend
    // on the buffer size.
    static constexpr int kBuf = 4;

    struct Stream {
        uint64_t b[6];  // start of the current substream
        uint64_t s[6];  // current state
        double buf[kBuf];
        int idx = kBuf;
    };

    Mat P1[64], P2[64];  // A^(2^76 * 2^j) for each MRG component
    uint64_t seed[6];
    Stream st[kStreams];
    long long lastPerson = -2;

    static inline uint64_t mulmod(uint64_t a, uint64_t b, uint64_t mod, uint64_t c) {
        uint64_t p = a * b;  // a, b < 2^32
        p = (p & 0xffffffffULL) + c * (p >> 32);
        p = (p & 0xffffffffULL) + c * (p >> 32);
        if (p >= mod) p -= mod;
        return p;
    }
    // Row i of A*v mod m. The three products (each below 2^64) are summed exactly in 128 bits
    // and reduced once, using 2^32 = c (mod m): the same result as reducing each product.
    static void matvec(const Mat A, const uint64_t* v, uint64_t* out, uint64_t mod, uint64_t c) {
        uint64_t r[3];
        for (int i = 0; i < 3; i++) {
            const u128 t = (u128)(A[i][0] * v[0]) + (u128)(A[i][1] * v[1]) +
                           (u128)(A[i][2] * v[2]);  // < 3 * 2^64
            // t = lo + 2^32 * hi with hi < 2^34, so lo + c * hi < 2^32 + 2^49.
            uint64_t x = (uint64_t)t & 0xffffffffULL;
            x += c * (uint64_t)(t >> 32);
            x = (x & 0xffffffffULL) + c * (x >> 32);  // < 2^32 + c * 2^17
            x = (x & 0xffffffffULL) + c * (x >> 32);  // < 2^32 + c
            while (x >= mod) x -= mod;
            r[i] = x;
        }
        out[0] = r[0]; out[1] = r[1]; out[2] = r[2];
    }
    static void matmat(const Mat A, const Mat B, Mat C, uint64_t mod, uint64_t c) {
        Mat r;
        for (int i = 0; i < 3; i++)
            for (int j = 0; j < 3; j++) {
                uint64_t t = mulmod(A[i][0], B[0][j], mod, c) + mulmod(A[i][1], B[1][j], mod, c) +
                             mulmod(A[i][2], B[2][j], mod, c);
                while (t >= mod) t -= mod;
                r[i][j] = t;
            }
        for (int i = 0; i < 3; i++)
            for (int j = 0; j < 3; j++) C[i][j] = r[i][j];
    }

    static void restart(Stream& x) {
        for (int i = 0; i < 6; i++) x.s[i] = x.b[i];
        x.idx = kBuf;
    }

    // Position x at substream n of the master seed.
    void jump(Stream& x, unsigned long long n) {
        for (int i = 0; i < 6; i++) x.b[i] = seed[i];
        for (int j = 0; n; j++, n >>= 1)
            if (n & 1ULL) {
                matvec(P1[j], x.b, x.b, M1, C1);
                matvec(P2[j], x.b + 3, x.b + 3, M2, C2);
            }
        restart(x);
    }

    inline double next(Stream& x) {
        if (x.idx >= kBuf) refill(x);
        return x.buf[x.idx++];
    }

    void refill(Stream& x) {
        int64_t a0 = (int64_t)x.s[0], a1 = (int64_t)x.s[1], a2 = (int64_t)x.s[2];
        int64_t b0 = (int64_t)x.s[3], b1 = (int64_t)x.s[4], b2 = (int64_t)x.s[5];
        const int64_t m1 = (int64_t)M1, m2 = (int64_t)M2;
        const double norm = 1.0 / (4294967087.0 + 1.0);
        for (int i = 0; i < kBuf; i++) {
            int64_t v = 1403580LL * a1 + (m1 - a0) * 810728LL;
            v = (v & 0xffffffffLL) + 209 * (v >> 32);
            v = (v & 0xffffffffLL) + 209 * (v >> 32);
            if (v >= m1) v -= m1;
            a0 = a1; a1 = a2; a2 = v;
            int64_t y = 527612LL * b2 + (m2 - b0) * 1370589LL;
            y = (y & 0xffffffffLL) + 22853 * (y >> 32);
            y = (y & 0xffffffffLL) + 22853 * (y >> 32);
            if (y >= m2) y -= m2;
            b0 = b1; b1 = b2; b2 = y;
            const double p1 = (double)v, p2 = (double)y;
            x.buf[i] = (p1 > p2) ? (p1 - p2) * norm : (p1 - p2 + 4294967087.0) * norm;
        }
        x.s[0] = (uint64_t)a0; x.s[1] = (uint64_t)a1; x.s[2] = (uint64_t)a2;
        x.s[3] = (uint64_t)b0; x.s[4] = (uint64_t)b1; x.s[5] = (uint64_t)b2;
        x.idx = 0;
    }

public:
    explicit PerPersonRngStreamRNG(const unsigned long* sd = nullptr) {
        static const uint64_t A1p76[3][3] = {
            {82758667ULL, 1871391091ULL, 4127413238ULL},
            {3672831523ULL, 69195019ULL, 1871391091ULL},
            {3672091415ULL, 3528743235ULL, 69195019ULL}};
        static const uint64_t A2p76[3][3] = {
            {1511326704ULL, 3759209742ULL, 1610795712ULL},
            {4292754251ULL, 1511326704ULL, 3889917532ULL},
            {3859662829ULL, 4292754251ULL, 3708466080ULL}};
        for (int i = 0; i < 6; i++) seed[i] = sd ? (uint64_t)sd[i] : 12345ULL;
        for (int i = 0; i < 3; i++)
            for (int j = 0; j < 3; j++) {
                P1[0][i][j] = A1p76[i][j];
                P2[0][i][j] = A2p76[i][j];
            }
        for (int k = 1; k < 64; k++) {
            matmat(P1[k - 1], P1[k - 1], P1[k], M1, C1);
            matmat(P2[k - 1], P2[k - 1], P2[k], M2, C2);
        }
    }

    void beginPerson(long long k) override {
        if (k == lastPerson + 1) {
            // Next person: advance each stream by kStreams substreams (P[2] = A^(4 * 2^76)).
            for (int s = 0; s < kStreams; s++) {
                matvec(P1[2], st[s].b, st[s].b, M1, C1);
                matvec(P2[2], st[s].b + 3, st[s].b + 3, M2, C2);
                restart(st[s]);
            }
        } else {
            for (int s = 0; s < kStreams; s++)
                jump(st[s], (unsigned long long)kStreams * (unsigned long long)k + (unsigned long long)s);
        }
        lastPerson = k;
    }

    double getInitiationRand() override { lInitiationRandCount++; return next(st[0]); }
    double getCessationRand() override { lCessationRandCount++; return next(st[1]); }
    double getMortalityRand() override { lMortalityRandCount++; return next(st[2]); }
    double getIndividualRand() override { lIndividualRandCount++; return next(st[3]); }
    void initialize() override {}
    void resetStrategy() override { lastPerson = -2; }
    // Substreams are chosen per person by beginPerson(), so segments need no offset.
    void incrementSubstreams() override {}
    void writeRNGState() override {}
    std::vector<double> getRNGStateFingerprint() override {
        std::vector<double> fp;
        fp.reserve(6 * kStreams);
        for (int s = 0; s < kStreams; s++)
            for (int i = 0; i < 6; i++) fp.push_back((double)st[s].s[i]);
        return fp;
    }
};

class PerPersonXoshiroRNG : public RNG_Strategy {
    static constexpr uint64_t kGamma = 0x9e3779b97f4a7c15ULL;  // SplitMix64 increment
    static constexpr int kStreams = 4;
    uint64_t key;
    uint64_t st[kStreams][4];

    static inline uint64_t rotl(uint64_t x, int k) { return (x << k) | (x >> (64 - k)); }
    // SplitMix64 (Steele, Lea & Flood 2014): advances z by kGamma and returns a mixed output.
    static inline uint64_t splitmix64(uint64_t& z) {
        z += kGamma;
        uint64_t r = z;
        r = (r ^ (r >> 30)) * 0xbf58476d1ce4e5b9ULL;
        r = (r ^ (r >> 27)) * 0x94d049bb133111ebULL;
        return r ^ (r >> 31);
    }
    // xoshiro256++ step, mapped to (0, 1) with 53 random bits (never exactly 0 or 1).
    static inline double next(uint64_t* t) {
        const uint64_t r = rotl(t[0] + t[3], 23) + t[0];
        const uint64_t u = t[1] << 17;
        t[2] ^= t[0];
        t[3] ^= t[1];
        t[1] ^= t[2];
        t[0] ^= t[3];
        t[2] ^= u;
        t[3] = rotl(t[3], 45);
        return ((r >> 11) + 0.5) * 0x1.0p-53;
    }

public:
    explicit PerPersonXoshiroRNG(uint64_t seed = 12345ULL) {
        // Mix the user seed once so nearby seeds give unrelated keys.
        uint64_t z = seed ^ 0x5348472d58534852ULL;  // "SHG-XSHR"
        key = splitmix64(z);
        for (int s = 0; s < kStreams; s++)
            for (int i = 0; i < 4; i++) st[s][i] = 0;
    }

    void beginPerson(long long k) override {
        for (int s = 0; s < kStreams; s++) {
            const uint64_t n = (uint64_t)kStreams * (uint64_t)k + (uint64_t)s;
            uint64_t z = key + 4ULL * n * kGamma;  // position 4n of the keyed SplitMix64 sequence
            uint64_t any = 0;
            for (int i = 0; i < 4; i++) any |= (st[s][i] = splitmix64(z));
            if (!any) st[s][0] = 1;  // xoshiro must not start from the all-zero state
        }
    }

    double getInitiationRand() override { lInitiationRandCount++; return next(st[0]); }
    double getCessationRand() override { lCessationRandCount++; return next(st[1]); }
    double getMortalityRand() override { lMortalityRandCount++; return next(st[2]); }
    double getIndividualRand() override { lIndividualRandCount++; return next(st[3]); }
    void initialize() override {}
    void resetStrategy() override {}
    // Streams are chosen per person by beginPerson(), so segments need no offset.
    void incrementSubstreams() override {}
    void writeRNGState() override {}
    std::vector<double> getRNGStateFingerprint() override {
        // 32-bit halves are exact in a double.
        return {(double)(key >> 32), (double)(key & 0xffffffffULL)};
    }
};

#endif  // RNG_PER_PERSON_H
