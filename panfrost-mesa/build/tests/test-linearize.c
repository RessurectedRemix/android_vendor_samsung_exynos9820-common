/* Host fault-injection model; compiles the exact helper from the patch. */
#include <assert.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <stdio.h>
enum pipe_format { SINGLE, MULTI };
struct pipe_resource { int compression_rate; struct pipe_resource *next; };
struct pipe_box { bool full; };
struct pipe_transfer { struct pipe_box box; };
struct pipe_screen { int dummy; };
struct panfrost_device { int dummy; };
struct pan_ptr { uint64_t gpu; void *cpu; };
struct panfrost_bo { uint32_t flags; size_t size; const char *label; struct pan_ptr ptr; int refs; };
struct pan_image_plane { struct { size_t data_size_B; } layout; uint64_t base; };
struct pan_image { struct { enum pipe_format format; } props; struct pan_image_plane *planes[3]; };
struct pan_crc_state { struct pan_ptr *ptr; };
struct panfrost_resource {
 struct pipe_resource base; struct panfrost_resource *separate_stencil, *shadow_image;
 struct panfrost_bo *bo; struct pan_image image; struct pan_image_plane plane;
 uint64_t modifier; bool modifier_constant, owns_label; struct pan_crc_state crc_state;
};
#define PAN_BO_SHARED 1
#define PAN_BO_GROWABLE 2
#define PAN_BO_DELAY_MMAP 4
#define PAN_BO_INVISIBLE 8
#define DRM_FORMAT_MOD_LINEAR 0
static int fail, allocations, stops, unrefs, replacements;
static size_t wanted;
static struct panfrost_device device;
static struct panfrost_bo newer;
static struct panfrost_device *pan_device(struct pipe_screen *s) { (void)s; return &device; }
static bool panfrost_box_covers_resource(const struct pipe_resource *r,const struct pipe_box *b) { (void)r; return b->full; }
static int util_format_get_num_planes(enum pipe_format f) { return f == SINGLE ? 1 : 2; }
static bool panfrost_resource_try_setup(struct pipe_screen *s,struct panfrost_resource *r,uint64_t m,enum pipe_format f,unsigned p) {
 (void)s; assert(p == 0); if(fail==1) return false;
 r->base.compression_rate=0; r->modifier=m; r->modifier_constant=true; r->image.props.format=f; r->image.planes[0]=&r->plane; r->plane.layout.data_size_B=wanted; return true;
}
static size_t panfrost_bo_size(struct panfrost_bo *bo) { return bo->size; }
static char *panfrost_resource_new_label(struct panfrost_resource *r,uint64_t m,const char *l) { (void)r;(void)m;(void)l; if(fail==2) return NULL; char *s=malloc(8); assert(s); memcpy(s,"linear",7); return s; }
static struct panfrost_bo *panfrost_bo_create(struct panfrost_device *d,size_t size,uint32_t flags,const char *label) {
 (void)d; ++allocations; assert(!(flags&(PAN_BO_DELAY_MMAP|PAN_BO_INVISIBLE))); if(fail==3) return NULL;
 newer=(struct panfrost_bo){.size=size,.flags=flags,.label=label,.ptr={.gpu=200},.refs=1}; return &newer;
}
static void pan_resource_afbcp_stop(struct panfrost_resource *r) { (void)r;++stops; }
static const char *panfrost_bo_replace_label(struct panfrost_bo *b,const char *l,bool set) { assert(!set); ++replacements; const char *old=b->label; b->label=l; return old; }
static void pan_crc_state_set_ptr(struct pan_crc_state *s,struct pan_ptr *p) { s->ptr=p; }
static void panfrost_bo_unreference(struct panfrost_bo *b) { ++unrefs; --b->refs; }
#include "linearize-helper.inc"
static void test(int mode) {
 fail=mode; allocations=stops=unrefs=replacements=0; wanted=64;
 struct pipe_screen s={0}; struct pipe_transfer t={.box={.full=true}};
 struct panfrost_bo old={.size=32,.ptr={.gpu=100},.refs=1,.flags=PAN_BO_DELAY_MMAP|PAN_BO_INVISIBLE};
 old.label=malloc(8); assert(old.label); memcpy((char*)old.label,"tiled",6);
 struct panfrost_resource r={.base={.compression_rate=3},.bo=&old,.modifier=99,.owns_label=true,.crc_state={.ptr=&old.ptr},.plane={.layout={.data_size_B=32},.base=100}};
 r.image.planes[0]=&r.plane; r.image.props.format=SINGLE;
 if(mode==4) wanted=16;
 if(mode==5) old.flags|=PAN_BO_SHARED;
 if(mode==6) t.box.full=false;
 if(mode==7) r.image.props.format=MULTI;
 if(mode==8) r.shadow_image=&r;
 if(mode==9) r.base.next=&r.base;
 if(mode==10) old.flags|=PAN_BO_GROWABLE;
 if(mode==11) r.separate_stencil=&r;
 bool ok=panfrost_linearize_tiled_resource(&s,&r,&t);
 if(mode==0||mode==4) {
   assert(ok&&stops==1&&r.modifier==0&&r.modifier_constant&&r.image.planes[0]==&r.plane&&r.base.compression_rate==0&&r.plane.layout.data_size_B==wanted);
   if(mode==0) { assert(r.bo==&newer&&r.plane.base==200&&r.crc_state.ptr==&newer.ptr&&old.refs==0&&replacements==1&&unrefs==1); free((char*)newer.label); }
   else { assert(r.bo==&old&&r.plane.base==100&&r.crc_state.ptr==&old.ptr&&unrefs==0&&allocations==0); free((char*)old.label); }
 } else {
   assert(!ok&&r.bo==&old&&r.modifier==99&&!r.modifier_constant&&r.image.planes[0]==&r.plane&&r.crc_state.ptr==&old.ptr&&r.base.compression_rate==3&&r.plane.layout.data_size_B==32&&old.refs==1&&stops==0&&unrefs==0&&replacements==0); free((char*)old.label);
 }
}
int main(void) { for(int i=0;i<12;++i)test(i); puts("LINEARIZATION_HOST_PASS: 12 scenarios (stubbed BO/layout APIs)"); }
