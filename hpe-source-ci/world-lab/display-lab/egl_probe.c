/* Minimal real EGL/GLES pixel validation; dynamic loading avoids installing
 * development headers or changing system packages. */
#include <dlfcn.h>
#include <stdio.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
typedef void* P;typedef int I;typedef unsigned int U;
#define LOAD(lib,n,t) t n=(t)dlsym(lib,#n);if(!n){fprintf(stderr,"missing %s\n",#n);return 1;}
int main(int argc,char**argv){
 P x=dlopen("libX11.so.6",RTLD_NOW),e=dlopen("libEGL.so.1",RTLD_NOW),g=dlopen("libGLESv2.so.2",RTLD_NOW);if(!x||!e||!g){fprintf(stderr,"dlopen failed %s\n",dlerror());return 2;}
 typedef P(*XOpen)(const char*);LOAD(x,XOpenDisplay,XOpen);typedef int(*XClose)(P);LOAD(x,XCloseDisplay,XClose);
 typedef P(*GetDisplay)(P);LOAD(e,eglGetDisplay,GetDisplay);typedef P(*GetProc)(const char*);LOAD(e,eglGetProcAddress,GetProc);
 typedef U(*Initialize)(P,I*,I*);LOAD(e,eglInitialize,Initialize);typedef U(*BindAPI)(U);LOAD(e,eglBindAPI,BindAPI);typedef U(*Choose)(P,const I*,P*,I,I*);LOAD(e,eglChooseConfig,Choose);
 typedef P(*CreateSurface)(P,P,const I*);LOAD(e,eglCreatePbufferSurface,CreateSurface);typedef P(*CreateContext)(P,P,P,const I*);LOAD(e,eglCreateContext,CreateContext);
 typedef U(*MakeCurrent)(P,P,P,P);LOAD(e,eglMakeCurrent,MakeCurrent);typedef I(*GetError)(void);LOAD(e,eglGetError,GetError);typedef U(*Terminate)(P);LOAD(e,eglTerminate,Terminate);
 typedef const unsigned char*(*GetString)(U);LOAD(g,glGetString,GetString);typedef void(*ClearColor)(float,float,float,float);LOAD(g,glClearColor,ClearColor);typedef void(*Clear)(U);LOAD(g,glClear,Clear);typedef void(*Read)(I,I,I,I,U,U,void*);LOAD(g,glReadPixels,Read);
 P xd=0,d=0;
 if(argc==2&&strcmp(argv[1],"surfaceless")==0){typedef P(*GetPlatform)(U,P,const I*);GetPlatform p=(GetPlatform)eglGetProcAddress("eglGetPlatformDisplayEXT");if(!p)return 3;d=p(0x31DD,0,0);}else{xd=XOpenDisplay(0);if(!xd){fprintf(stderr,"XOpenDisplay failed\n");return 3;}d=eglGetDisplay(xd);}
 I a=0,b=0;if(!d||!eglInitialize(d,&a,&b)){fprintf(stderr,"eglInitialize failed 0x%x\n",eglGetError());return 4;}
 if(!eglBindAPI(0x30A0)){fprintf(stderr,"eglBindAPI failed 0x%x\n",eglGetError());return 5;}
 I configattrs[]={0x3033,1,0x3040,0x0040,0x3024,8,0x3023,8,0x3022,8,0x3021,8,0x3038};P c=0;I count=0;if(!eglChooseConfig(d,configattrs,&c,1,&count)||count<1){fprintf(stderr,"eglChooseConfig failed 0x%x\n",eglGetError());return 6;}
 I surfaceattrs[]={0x3057,64,0x3056,64,0x3038};P s=eglCreatePbufferSurface(d,c,surfaceattrs);I ctxattrs[]={0x3098,3,0x3038};P ctx=eglCreateContext(d,c,0,ctxattrs);if(!s||!ctx||!eglMakeCurrent(d,s,s,ctx)){fprintf(stderr,"eglMakeCurrent failed 0x%x\n",eglGetError());return 7;}
 const unsigned char*vendor=glGetString(0x1F00),*renderer=glGetString(0x1F01),*version=glGetString(0x1F02);printf("EGL%d.%d vendor=%s renderer=%s version=%s\n",a,b,vendor,renderer,version);if(!renderer)return 8;
 glClearColor(.25f,.5f,.75f,1.f);glClear(0x4000);uint8_t px[4]={0};glReadPixels(32,32,1,1,0x1908,0x1401,px);printf("Actual rendered GL pixel RGBA %u %u %u %u\n",px[0],px[1],px[2],px[3]);if(px[0]<62||px[0]>65||px[1]<126||px[1]>129||px[2]<190||px[2]>193||px[3]!=255)return 9;
 eglMakeCurrent(d,0,0,0);eglTerminate(d);if(xd)XCloseDisplay(xd);puts("PASS real software GL context and rendered pixel");return 0;
}
