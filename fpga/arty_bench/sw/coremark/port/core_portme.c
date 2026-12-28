/* Bare-metal CoreMark port: SoC cycle counter, UART output. The CoreMark sources
   themselves (core_*.c, coremark.h) are the unmodified EEMBC files. */
#include "coremark.h"
#include "core_portme.h"

#if VALIDATION_RUN
volatile ee_s32 seed1_volatile = 0x3415;
volatile ee_s32 seed2_volatile = 0x3415;
volatile ee_s32 seed3_volatile = 0x66;
#endif
#if PERFORMANCE_RUN
volatile ee_s32 seed1_volatile = 0x0;
volatile ee_s32 seed2_volatile = 0x0;
volatile ee_s32 seed3_volatile = 0x66;
#endif
#if PROFILE_RUN
volatile ee_s32 seed1_volatile = 0x8;
volatile ee_s32 seed2_volatile = 0x8;
volatile ee_s32 seed3_volatile = 0x8;
#endif
volatile ee_s32 seed4_volatile = ITERATIONS;
volatile ee_s32 seed5_volatile = 0;

#define REG(a) (*(volatile ee_u32 *)(a))
/* SoC cycle counter: independent of each core's mcycle CSR. */
static ee_u32 rdmcycle(void){ return REG(0x20000008); }

#define GETMYTIME(_t)        (*_t = rdmcycle())
#define MYTIMEDIFF(fin, ini) ((fin) - (ini))
#define TIMER_RES_DIVIDER    1
#define EE_TICKS_PER_SEC     (CLOCKS_PER_SEC / TIMER_RES_DIVIDER)

static CORETIMETYPE start_time_val, stop_time_val;
void start_time(void){ GETMYTIME(&start_time_val); }
void stop_time(void){  GETMYTIME(&stop_time_val); }
CORE_TICKS get_time(void){ return (CORE_TICKS)(MYTIMEDIFF(stop_time_val, start_time_val)); }
secs_ret time_in_secs(CORE_TICKS ticks){ return ((secs_ret)ticks) / (secs_ret)EE_TICKS_PER_SEC; }

ee_u32 default_num_contexts = MULTITHREAD;

#if MULTITHREAD > 1
/* One copy of the benchmark on every hart. Hart h > 0 waits for job[h], which is 0 from the start (data memory and .bss are zero). */
static core_results *volatile job[MULTITHREAD];
static volatile ee_u32 finished[MULTITHREAD];
static core_results *own; static int started, waited;
void hart_worker(int h){ if (h >= MULTITHREAD) return; while (!job[h]) {} iterate(job[h]); finished[h] = 1; }
ee_u8 core_start_parallel(core_results *res){ if (started == 0) own = res; else job[started] = res; started++; return 0; }
/* the first call is for the copy of hart 0, which runs here */
ee_u8 core_stop_parallel(core_results *res){ (void)res; if (waited == 0) iterate(own); else while (!finished[waited]) {} waited++; return 0; }
#endif

void portable_init(core_portable *p, int *argc, char *argv[]){ (void)argc;(void)argv; p->portable_id=1;
    ee_printf("CoreMark starts, %d iterations\n", ITERATIONS); }   /* start mark for the clock of the PC, not timed */
void uart_send_char(char c){ while (REG(0x10000004) & 1) {} REG(0x10000000) = (ee_u32)(unsigned char)c; }

void portable_fini(core_portable *p){
    ee_u32 t = (ee_u32)get_time();
    /* CoreMark/MHz = iterations of all harts * 1e6 / cycles, printed with 3 decimals */
    ee_u32 m = (ee_u32)((unsigned long long)ITERATIONS * MULTITHREAD * 1000000000ULL / t);
    p->portable_id = 0;
    ee_printf("Core clock (Hz)  : %lu\n", (unsigned long)CLOCKS_PER_SEC);
    ee_printf("Harts            : %d\n", MULTITHREAD);
    ee_printf("CoreMark/MHz     : %lu.%03lu\n", (unsigned long)(m / 1000), (unsigned long)(m % 1000));
    while (REG(0x10000004) & 1) {}
    REG(0x20000000) = 0;   /* the verdict is the report text (CRC checks) */
    for(;;){}
}
