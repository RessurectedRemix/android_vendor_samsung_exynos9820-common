#!/usr/bin/env python3
from pathlib import Path
import sys
root=Path(sys.argv[1])
def replace(p,old,new):
 s=p.read_text()
 if new in s:
  return
 if old in s:
  assert s.count(old)==1,p
  p.write_text(s.replace(old,new))
 else:
  raise RuntimeError('Unexpected Mesa source layout: '+str(p))
p=root/'src/egl/drivers/dri2/platform_android.c'
replace(p,'   case DRI_LOADER_CAP_RGBA_ORDERING:\n      return 1;','   case DRI_LOADER_CAP_RGBA_ORDERING:\n#if ANDROID_API_LEVEL >= 26\n   case DRI_LOADER_CAP_FP16:\n#endif\n      return 1;')
replace(p,'      {HAL_PIXEL_FORMAT_BGRA_8888, PIPE_FORMAT_BGRA8888_UNORM},\n','''      {HAL_PIXEL_FORMAT_BGRA_8888, PIPE_FORMAT_BGRA8888_UNORM},
#if ANDROID_API_LEVEL >= 26
      /* Android HWUI requests floating-point and 10-bit window configs. */
      {HAL_PIXEL_FORMAT_RGBA_1010102, PIPE_FORMAT_R10G10B10A2_UNORM},
      {HAL_PIXEL_FORMAT_RGBA_FP16, PIPE_FORMAT_R16G16B16A16_FLOAT},
#endif
''')
p=root/'src/gallium/drivers/panfrost/pan_resource.c'
helper='''/* A linear row pitch can require a larger BO than the tiled layout. Only
 * commit the new layout once the replacement allocation is ready, so a failed
 * allocation can still write back using the original tiled representation.
 */
static bool
panfrost_linearize_tiled_resource(struct pipe_screen *screen,
                                  struct panfrost_resource *rsrc)
{
   struct panfrost_device *dev = pan_device(screen);
   struct panfrost_resource linear = {.base = rsrc->base};
   enum pipe_format format = rsrc->image.props.format;

   if (!panfrost_resource_try_setup(screen, &linear, DRM_FORMAT_MOD_LINEAR,
                                    format, 0))
      return false;

   if (linear.plane.layout.data_size_B > panfrost_bo_size(rsrc->bo)) {
      char *label = panfrost_resource_new_label(rsrc, DRM_FORMAT_MOD_LINEAR, NULL);
      if (!label)
         return false;

      uint32_t flags = rsrc->bo->flags & ~(PAN_BO_DELAY_MMAP | PAN_BO_INVISIBLE);
      struct panfrost_bo *bo = panfrost_bo_create(
         dev, linear.plane.layout.data_size_B, flags, label);
      if (!bo) {
         free(label);
         return false;
      }

      if (rsrc->owns_label) {
         char *old_label = (char *)panfrost_bo_replace_label(
            rsrc->bo, "Discarded tiled streaming BO", false);
         free(old_label);
      }
      panfrost_bo_unreference(rsrc->bo);
      rsrc->bo = bo;
      rsrc->plane.base = bo->ptr.gpu;
      rsrc->owns_label = true;
   }

   pan_resource_afbcp_stop(rsrc);
   panfrost_resource_setup(screen, rsrc, DRM_FORMAT_MOD_LINEAR, format, 0);
   return true;
}

'''
replace(p,'static void\npanfrost_ptr_unmap(struct pipe_context *pctx, struct pipe_transfer *transfer)\n',helper+'static void\npanfrost_ptr_unmap(struct pipe_context *pctx, struct pipe_transfer *transfer)\n')
replace(p,'   if (trans->map) {\n      struct panfrost_bo *bo = prsrc->bo;\n\n','   if (trans->map) {\n')
old='''            if (panfrost_should_linear_convert(ctx, prsrc, transfer)) {
               pan_resource_afbcp_stop(prsrc);
               panfrost_resource_setup(screen, prsrc, DRM_FORMAT_MOD_LINEAR,
                                       prsrc->image.props.format, 0);

               /* converting the resource from tiled to linear and back
                * shouldn't increase memory usage...
                */
               assert(prsrc->plane.layout.data_size_B <= panfrost_bo_size(bo));

               util_copy_rect(
                  bo->ptr.cpu + prsrc->plane.layout.slices[0].offset_B,'''
new='''            if (panfrost_should_linear_convert(ctx, prsrc, transfer) &&
                panfrost_linearize_tiled_resource(screen, prsrc)) {
               util_copy_rect(
                  prsrc->bo->ptr.cpu + prsrc->plane.layout.slices[0].offset_B,'''
replace(p,old,new)
print('Prepared Android EGL formats and safe Panfrost streaming conversion')
