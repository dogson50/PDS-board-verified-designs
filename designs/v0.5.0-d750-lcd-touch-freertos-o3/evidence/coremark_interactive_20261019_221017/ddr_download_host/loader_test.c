
#define XINGSHU_DDR_LOADER_HOST_TEST 1
#include "ddr_loader.c"
#include <assert.h>
#include <string.h>
#include <fcntl.h>
#include <io.h>
static uint8_t memory[APP_IMAGE_BYTES+64];
static const char *output;
volatile uint8_t *host_ddr(uint32_t address) {
    assert(address>=APP_IMAGE_ADDRESS&&address-APP_IMAGE_ADDRESS<=APP_IMAGE_BYTES);
    return memory+32+(address-APP_IMAGE_ADDRESS);
}
void host_application_start(void) {
    unsigned i; FILE *f;
    for(i=0;i<32;++i) assert(memory[i]==0xa5&&memory[APP_IMAGE_BYTES+32+i]==0xa5);
    f=fopen(output,"wb"); assert(f);
    assert(fwrite(memory+32,1,APP_IMAGE_BYTES,f)==APP_IMAGE_BYTES); fclose(f);
    exit(0);
}
int main(int argc,char **argv) {
    _setmode(_fileno(stdin),_O_BINARY); _setmode(_fileno(stdout),_O_BINARY);
    assert(argc==2); output=argv[1]; memset(memory,0xa5,sizeof(memory));
    ddr_loader_main(); return 1;
}
