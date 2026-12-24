// Read-only DDC/CI + EDID probe for Apple Silicon (no settings are modified).
// Reads EDID (I2C 0x50) to identify each display, then issues a DDC/CI
// "Get VCP Feature" READ request for brightness (0x10) and power mode (0xD6).
// Based on the public m1ddc approach (IOAVService private API).
#include <stdio.h>
#include <stdint.h>
#include <string.h>
#include <unistd.h>
#include <dlfcn.h>
#include <IOKit/IOKitLib.h>
#include <CoreFoundation/CoreFoundation.h>

typedef CFTypeRef IOAVServiceRef;
typedef IOAVServiceRef (*CreateFn)(CFAllocatorRef, io_service_t);
typedef IOReturn (*ReadFn)(IOAVServiceRef, uint32_t, uint32_t, void*, uint32_t);
typedef IOReturn (*WriteFn)(IOAVServiceRef, uint32_t, uint32_t, void*, uint32_t);
static CreateFn pCreate; static ReadFn pRead; static WriteFn pWrite;

static int resolve(void){
    const char* paths[]={
        "/System/Library/PrivateFrameworks/CoreDisplay.framework/CoreDisplay",
        "/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics",
        "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices",
        NULL};
    for(int i=0;paths[i];i++) dlopen(paths[i],RTLD_LAZY);
    pCreate=(CreateFn)dlsym(RTLD_DEFAULT,"IOAVServiceCreateWithService");
    if(!pCreate) pCreate=(CreateFn)dlsym(RTLD_DEFAULT,"IOAVServiceCreateWithServiceID");
    pRead=(ReadFn)dlsym(RTLD_DEFAULT,"IOAVServiceReadI2C");
    pWrite=(WriteFn)dlsym(RTLD_DEFAULT,"IOAVServiceWriteI2C");
    if(!pCreate||!pRead||!pWrite){
        printf("symbol resolve failed: create=%p read=%p write=%p\n",(void*)pCreate,(void*)pRead,(void*)pWrite);
        return -1;
    }
    return 0;
}
#define IOAVServiceCreateWithServiceID pCreate
#define IOAVServiceReadI2C pRead
#define IOAVServiceWriteI2C pWrite

#define DDC_ADDR 0x37
#define EDID_ADDR 0x50

static uint8_t xorsum(uint8_t seed, const uint8_t* b, int n){
    uint8_t c = seed; for(int i=0;i<n;i++) c ^= b[i]; return c;
}

static void read_edid(IOAVServiceRef svc, char* name){
    uint8_t edid[128]; memset(edid,0,sizeof edid);
    // some sinks need a dummy write of the offset first
    uint8_t off=0;
    IOAVServiceWriteI2C(svc, EDID_ADDR, 0, &off, 1);
    usleep(20000);
    IOReturn r = IOAVServiceReadI2C(svc, EDID_ADDR, 0, edid, 128);
    if(r!=0){ printf("  EDID read failed (IOReturn=0x%x)\n", r); name[0]=0; return; }
    if(edid[0]!=0x00||edid[1]!=0xff){ printf("  EDID header invalid\n"); name[0]=0; return; }
    // monitor name is in descriptor blocks (0xFC) at offsets 54,72,90,108
    name[0]=0;
    for(int d=0; d<4; d++){
        int o=54+d*18;
        if(edid[o]==0&&edid[o+1]==0&&edid[o+3]==0xFC){
            int j=0; for(int k=o+5;k<o+18 && edid[k]!=0x0a;k++) name[j++]=edid[k];
            name[j]=0; break;
        }
    }
    uint16_t mfg=(edid[8]<<8)|edid[9];
    uint16_t prod=edid[10]|(edid[11]<<8);
    printf("  EDID OK: mfg=0x%04X prod=0x%04X name=\"%s\"\n", mfg, prod, name);
}

static int get_vcp(IOAVServiceRef svc, uint8_t vcp, int* cur, int* max){
    // Get VCP Feature request: data=[0x82,0x01,vcp,chk]; I2C offset=0x51 (source addr)
    uint8_t msg[4]={0x82,0x01,vcp,0};
    msg[3]=0x6E ^ 0x51 ^ msg[0] ^ msg[1] ^ msg[2];
    IOReturn w=0;
    for(int i=0;i<2;i++){ usleep(10000); w=IOAVServiceWriteI2C(svc,0x37,0x51,msg,4); if(w)break; }
    if(w!=0){ printf("  VCP 0x%02X write failed (0x%x)\n",vcp,w); return -1; }
    uint8_t rep[12];
    for(int attempt=0; attempt<4; attempt++){
        usleep(50000);
        memset(rep,0,sizeof rep);
        IOReturn r=IOAVServiceReadI2C(svc,0x37,0x51,rep,12);
        if(r!=0){ continue; }
        if(rep[0]!=0x6E || (rep[1]!=0x88 && rep[1]!=0x51) || rep[2]!=0x02 || rep[4]!=vcp) continue;
        uint8_t chk=0x50 ^ 0x6E ^ 0x88; for(int i=2;i<10;i++) chk^=rep[i];
        if(chk!=rep[10]) continue;
        int result=rep[3];
        int mx=(rep[6]<<8)|rep[7];
        int cv=(rep[8]<<8)|rep[9];
        printf("  VCP 0x%02X: result=0x%02X (%s) current=%d max=%d\n",
               vcp,result, result==0?"OK/supported":(result==1?"UNSUPPORTED":"?"), cv, mx);
        if(cur)*cur=cv; if(max)*max=mx;
        return result==0?0:(result==1?-2:-3);
    }
    printf("  VCP 0x%02X: no valid reply after retries (raw:",vcp);
    for(int i=0;i<12;i++)printf(" %02x",rep[i]); printf(")\n");
    return -4;
}

int main(void){
    if(resolve()!=0) return 1;
    io_iterator_t it;
    kern_return_t kr=IOServiceGetMatchingServices(kIOMainPortDefault,
        IOServiceMatching("DCPAVServiceProxy"), &it);
    if(kr!=KERN_SUCCESS){ printf("no DCPAVServiceProxy matching (0x%x)\n",kr); return 1; }
    io_service_t s; int idx=0;
    while((s=IOIteratorNext(it))){
        idx++;
        printf("=== Display service #%d (io_service 0x%x) ===\n", idx, s);
        IOAVServiceRef svc=IOAVServiceCreateWithServiceID(kCFAllocatorDefault,s);
        if(!svc){ printf("  IOAVServiceCreate failed\n"); IOObjectRelease(s); continue; }
        char name[64]; read_edid(svc,name);
        int cur=-1,mx=-1;
        get_vcp(svc,0x10,&cur,&mx); // brightness
        get_vcp(svc,0xD6,NULL,NULL); // power mode
        CFRelease(svc);
        IOObjectRelease(s);
    }
    IOObjectRelease(it);
    if(idx==0) printf("No external display services found.\n");
    return 0;
}