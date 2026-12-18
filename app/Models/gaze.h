// MobileGaze MobileOne S0. Fixed, SHA-256 pinned model and ONNX Runtime.
// Only the isolated arm64 camera worker loads this runtime.
#pragma once
#include <math.h>
#include <onnxruntime_c_api.h>

enum { SIDE=448, PLANE=SIDE*SIDE, BINS=90 };
static const OrtApi *ort;
static OrtEnv *env;
static OrtSession *session;
static OrtValue *input, *outputs[2];
static float pixels[3*PLANE], logits[2][BINS];

static bool ok(OrtStatus *status) {
    if (!status) return true;
    fprintf(stderr,"MobileGaze: %s\n",ort->GetErrorMessage(status));
    ort->ReleaseStatus(status);
    return false;
}

static bool gaze_start(const char *library,const char *model) {
    void *lib=dlopen(library,RTLD_NOW|RTLD_LOCAL);
    if (!lib) return false;
    const OrtApiBase *(*base)(void)=dlsym(lib,"OrtGetApiBase");
    if (!base || !(ort=base()->GetApi(ORT_API_VERSION))) return false;
    OrtSessionOptions *options=NULL;
    OrtMemoryInfo *cpu=NULL;
    // Start failures exit the worker before it signals readiness.
    if (!ok(ort->CreateEnv(ORT_LOGGING_LEVEL_ERROR,"gaze",&env)) ||
        !ok(ort->CreateSessionOptions(&options)) ||
        !ok(ort->SetIntraOpNumThreads(options,1)) ||
        !ok(ort->SetInterOpNumThreads(options,1)) ||
        !ok(ort->DisableCpuMemArena(options)) ||
        !ok(ort->CreateSession(env,model,options,&session))) return false;
    ort->ReleaseSessionOptions(options);
    const int64_t shape[]={1,3,SIDE,SIDE}, outputShape[]={1,BINS};
    if (!ok(ort->CreateCpuMemoryInfo(OrtArenaAllocator,OrtMemTypeDefault,&cpu)) ||
        !ok(ort->CreateTensorWithDataAsOrtValue(cpu,pixels,sizeof pixels,shape,4,
            ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT,&input))) return false;
    for (int i=0;i<2;i++)
        if (!ok(ort->CreateTensorWithDataAsOrtValue(cpu,logits[i],sizeof logits[i],outputShape,2,
            ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT,&outputs[i]))) return false;
    ort->ReleaseMemoryInfo(cpu);
    return true;
}

static void gaze_stop(void) {
    ort->ReleaseValue(input);
    for (int i=0;i<2;i++) ort->ReleaseValue(outputs[i]);
    ort->ReleaseSession(session);
    ort->ReleaseEnv(env);
}

static float angle(const float *values) {
    float peak=values[0], sum=0, weighted=0;
    for (int i=1;i<BINS;i++) peak=fmaxf(peak,values[i]);
    for (int i=0;i<BINS;i++) {
        float p=expf(values[i]-peak);
        sum+=p;
        weighted+=i*p;
    }
    return (4.f*weighted/sum-180.f)*(float)(M_PI/180.);
}

// Return a missing measurement for invalid geometry, a fatal error for
// inference failure. out = valid, yaw radians, pitch radians.
static bool gaze_predict(const uint8_t *rgba,const float *face,float *out) {
    float left=640,top=360,right=0,bottom=0;
    for (int i=0;i<468;i++) {
        float x=face[2*i]*640,y=face[2*i+1]*360;
        if (!isfinite(x) || !isfinite(y)) return true;
        left=fminf(left,x); right=fmaxf(right,x);
        top=fminf(top,y); bottom=fmaxf(bottom,y);
    }
    if (left<0 || right>=640 || top<0 || bottom>=360 ||
        right-left<64 || bottom-top<64) return true;
    // Bilinear RGB crop, ImageNet normalization, planar float input.
    const float mean[]={.485f,.456f,.406f}, sd[]={.229f,.224f,.225f};
    for (int j=0;j<SIDE;j++) {
        float y=top+(j+.5f)*(bottom-top)/SIDE;
        int iy=(int)y;
        float fy=y-iy;
        for (int i=0;i<SIDE;i++) {
            float x=left+(i+.5f)*(right-left)/SIDE;
            int ix=(int)x;
            float fx=x-ix;
            const uint8_t *a=rgba+4*(iy*640+ix);
            const uint8_t *b=a+(iy<359 ? 2560 : 0);
            int dx=ix<639 ? 4 : 0;
            for (int c=0;c<3;c++) {
                float v=(1-fy)*((1-fx)*a[c]+fx*a[c+dx])+fy*((1-fx)*b[c]+fx*b[c+dx]);
                pixels[c*PLANE+j*SIDE+i]=(v/255.f-mean[c])/sd[c];
            }
        }
    }
    const char *names[]={"input"}, *angles[]={"yaw","pitch"};
    const OrtValue *inputs[]={input};
    if (!ok(ort->Run(session,NULL,names,inputs,1,angles,2,outputs))) return false;
    float yaw=angle(logits[0]), pitch=angle(logits[1]);
    if (isfinite(yaw) && isfinite(pitch)) {
        out[0]=1; out[1]=yaw; out[2]=pitch;
    }
    return true;
}
