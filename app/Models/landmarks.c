// Local camera worker. ABI pinned to the arm64 MediaPipe 1.4.0 wheel's
// tasks/python/{core,vision,components/containers} ctypes declarations.
// Never load the runtime into the process that has desktop permissions.
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <dlfcn.h>
#include <stdlib.h>
#include "gaze.h"

typedef struct {
    const char *buffer;
    unsigned bytes;
    const char *path;
    int fd, delegate, environment, system;
    const char *version, *ca, *app, *app_version, *npu;
    int threads;
    bool xnnpack;
    const char *kernel, *serialized, *token;
    int gpu;
    uintptr_t runtime, accelerator;
    void *context;
} Base;
typedef struct {
    Base base;
    int mode, count;
    float detection, presence, tracking;
    bool shapes, matrix; // hand options use these two bytes as alignment padding
    void *callback, *user;
} Options;
typedef struct {
    float x,y,z;
    bool has_visibility;
    float visibility;
    bool has_presence;
    float presence;
    char *name;
} Point;
typedef struct { Point *data; uint32_t size; } Points;
typedef struct { void *data; uint32_t count; } Group;
typedef struct { Group first, second, third; } Result;
_Static_assert(sizeof(Options)==184 && sizeof(Point)==40 && sizeof(Result)==48 && sizeof(Base)==144,"Unexpected ABI");
typedef int (*Create)(Options *,void **,char **);
typedef int (*Detect)(void *,void *,void *,Result *,char **);
typedef void (*Release)(Result *);
typedef int (*Close)(void *,char **);
typedef int (*Image)(int,int,int,uint8_t *,int,void **,char **);
typedef void (*FreeImage)(void *);
#define LOAD(type, name) type name = (type)dlsym(lib,#name); if (!name) return 3

static void copy(Group group,int count,float *out) {
    if (group.count != 1 || !group.data) return;
    Points *points = group.data;
    if (!points->data || points->size != count) return;
    for (int i=0;i<count;i++) {
        out[2*i]=points->data[i].x;
        out[2*i+1]=points->data[i].y;
    }
}
int main(int argc,char **argv) {
    if (argc!=6) return 1;
    void *lib = dlopen(argv[1],RTLD_NOW|RTLD_LOCAL);
    if (!lib) return 2;
    LOAD(Create,MpFaceLandmarkerCreate);
    LOAD(Create,MpHandLandmarkerCreate);
    LOAD(Detect,MpFaceLandmarkerDetectImage);
    LOAD(Detect,MpHandLandmarkerDetectImage);
    LOAD(Release,MpFaceLandmarkerCloseResult);
    LOAD(Release,MpHandLandmarkerCloseResult);
    LOAD(Close,MpFaceLandmarkerClose);
    LOAD(Close,MpHandLandmarkerClose);
    LOAD(Image,MpImageCreateFromUint8Data);
    LOAD(FreeImage,MpImageFree);
    Options opt = {.base={.path=argv[2],.fd=-1,.delegate=1,.system=2,.threads=1,.xnnpack=true},
        .mode=1,.count=2,.detection=.55f,.presence=.6f,.tracking=.5f};
    char *error=NULL;
    void *face=NULL,*hand=NULL;
    if (MpFaceLandmarkerCreate(&opt,&face,&error)) return 4;
    opt.base.path=argv[3];
    if (MpHandLandmarkerCreate(&opt,&hand,&error)) return 5;
    if (!gaze_start(argv[4],argv[5])) return 12;
    // Exactly one frame in flight. No disk, camera, mic or network APIs.
    static uint8_t rgba[640*360*4];
    if (putchar(1)==EOF || fflush(stdout)) return 6;
    // Independent frames avoid carrying a tracked hand across scene changes.
    while (fread(rgba,sizeof(rgba),1,stdin)==1) {
        void *image=NULL;
        if (MpImageCreateFromUint8Data(2,640,360,rgba,sizeof(rgba),&image,&error)) return 8;
        Result f={0},h={0};
        if (MpFaceLandmarkerDetectImage(face,image,NULL,&f,&error)) return 9;
        if (MpHandLandmarkerDetectImage(hand,image,NULL,&h,&error)) return 10;
        float out[1003] = {f.first.count,h.second.count};
        copy(f.first,478,out+2);
        copy(h.second,21,out+958);
        if (f.first.count==1 && !gaze_predict(rgba,out+2,out+1000)) return 13;
        MpFaceLandmarkerCloseResult(&f);
        MpHandLandmarkerCloseResult(&h);
        MpImageFree(image);
        if (fwrite(out,sizeof(out),1,stdout)!=1 || fflush(stdout)) return 11;
    }
    gaze_stop();
    MpHandLandmarkerClose(hand,&error);
    MpFaceLandmarkerClose(face,&error);
    return 0;
}
