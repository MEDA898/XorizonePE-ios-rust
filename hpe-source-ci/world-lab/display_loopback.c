/* Defense-in-depth for an isolated local headless Game lab. Refuse external
 * IP network destinations; allow Unix sockets and loopback only. No account,
 * server, telemetry access or DNS lookup outside the controlled test. */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <errno.h>
#include <netdb.h>
#include <netinet/in.h>
#include <arpa/inet.h>
#include <sys/socket.h>
#include <string.h>
static int allowed(const struct sockaddr *a, socklen_t n){
 if(!a) return 1;
 if(a->sa_family==AF_UNIX || a->sa_family==AF_UNSPEC)return 1;
 if(a->sa_family==AF_INET && n>=sizeof(struct sockaddr_in))return (ntohl(((const struct sockaddr_in*)a)->sin_addr.s_addr)>>24)==127;
 if(a->sa_family==AF_INET6 && n>=sizeof(struct sockaddr_in6)){
  const struct in6_addr *ip=&((const struct sockaddr_in6*)a)->sin6_addr;
  if(IN6_IS_ADDR_LOOPBACK(ip))return 1;
  if(IN6_IS_ADDR_V4MAPPED(ip))return ip->s6_addr[12]==127;
 }
 return 0;
}
int connect(int fd,const struct sockaddr*a,socklen_t n){if(!allowed(a,n)){errno=EPERM;return -1;}int(*fn)(int,const struct sockaddr*,socklen_t)=dlsym(RTLD_NEXT,"connect");return fn(fd,a,n);}
int bind(int fd,const struct sockaddr*a,socklen_t n){int(*fn)(int,const struct sockaddr*,socklen_t)=dlsym(RTLD_NEXT,"bind");if(a&&a->sa_family==AF_INET&&n>=sizeof(struct sockaddr_in)){struct sockaddr_in x=*(const struct sockaddr_in*)a;if(x.sin_addr.s_addr==htonl(INADDR_ANY)){x.sin_addr.s_addr=htonl(INADDR_LOOPBACK);return fn(fd,(const struct sockaddr*)&x,sizeof x);}}if(a&&a->sa_family==AF_INET6&&n>=sizeof(struct sockaddr_in6)){struct sockaddr_in6 x=*(const struct sockaddr_in6*)a;if(IN6_IS_ADDR_UNSPECIFIED(&x.sin6_addr)){x.sin6_addr=in6addr_loopback;return fn(fd,(const struct sockaddr*)&x,sizeof x);}}if(!allowed(a,n)){errno=EPERM;return -1;}return fn(fd,a,n);}
ssize_t sendto(int fd,const void*b,size_t l,int f,const struct sockaddr*a,socklen_t n){if(!allowed(a,n)){errno=EPERM;return -1;}ssize_t(*fn)(int,const void*,size_t,int,const struct sockaddr*,socklen_t)=dlsym(RTLD_NEXT,"sendto");return fn(fd,b,l,f,a,n);}
ssize_t sendmsg(int fd,const struct msghdr*m,int f){if(m&&!allowed(m->msg_name,m->msg_namelen)){errno=EPERM;return -1;}ssize_t(*fn)(int,const struct msghdr*,int)=dlsym(RTLD_NEXT,"sendmsg");return fn(fd,m,f);}
int getaddrinfo(const char*node,const char*service,const struct addrinfo*h,struct addrinfo**res){
 if(node&&strcmp(node,"localhost")!=0){struct sockaddr_in a={.sin_family=AF_INET};struct sockaddr_in6 b={.sin6_family=AF_INET6};int ok=(inet_pton(AF_INET,node,&a.sin_addr)==1&&allowed((struct sockaddr*)&a,sizeof a))||(inet_pton(AF_INET6,node,&b.sin6_addr)==1&&allowed((struct sockaddr*)&b,sizeof b));if(!ok)return EAI_NONAME;}
 int(*fn)(const char*,const char*,const struct addrinfo*,struct addrinfo**)=dlsym(RTLD_NEXT,"getaddrinfo");return fn(node,service,h,res);
}
