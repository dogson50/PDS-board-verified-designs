/* Small bare-metal output adapter. No benchmark algorithm is changed.
 * Supports every non-debug format used by the pinned canonical CoreMark.
 * Floating conversion is outside the measured iterate() region. */
#include "coremark.h"
#include "console.h"
#include <stdarg.h>
#include <stdint.h>
#include "benchmark_internal.h"
static int printed;
static void put(char c) { console_putc(c); ++printed; }
static void number(uint64_t v, unsigned base, unsigned width, char fill) {
    char b[32]; unsigned n=0;
    do { b[n++]="0123456789abcdef"[v%base]; v/=base; } while(v);
    while(width>n) { put(fill); --width; }
    while(n) put(b[--n]);
}
int ee_printf(const char *f, ...) {
    va_list ap; va_start(ap,f); benchmark_observe(f,ap); console_lock(); printed=0;
    while(*f) {
        if(*f!='%') { put(*f++); continue; }
        ++f; unsigned width=0,precision=6; char fill=' '; int lng=0;
        if(*f=='0') { fill='0'; ++f; }
        while(*f>='0'&&*f<='9')width=width*10+(unsigned)(*f++-'0');
        if(*f=='.') { ++f;precision=0;while(*f>='0'&&*f<='9')precision=precision*10+(unsigned)(*f++-'0'); }
        if(*f=='l') { lng=1; ++f; }
        char c=*f++;
        if(c=='s') { const char *s=va_arg(ap,const char*); while(*s)put(*s++); }
        else if(c=='c')put((char)va_arg(ap,int));
        else if(c=='%')put('%');
        else if(c=='u'||c=='x') { uint64_t v=lng?va_arg(ap,unsigned long):va_arg(ap,unsigned int);number(v,c=='x'?16:10,width,fill); }
        else if(c=='d') { int64_t v=lng?va_arg(ap,long):va_arg(ap,int); if(v<0){put('-');v=-v;}number((uint64_t)v,10,width,fill); }
#if HAS_FLOAT
        else if(c=='f') {
            double v=va_arg(ap,double);if(v<0){put('-');v=-v;}
            if(precision>9)precision=9;
            uint32_t scale=1;for(unsigned i=0;i<precision;++i)scale*=10;
            uint64_t rounded=(uint64_t)(v*(double)scale+0.5);
            number(rounded/scale,10,0,' ');
            if(precision){put('.');number(rounded%scale,10,precision,'0');}
        }
#endif
        else { put('%');put(c); }
    }
    va_end(ap); console_unlock(); return printed;
}
