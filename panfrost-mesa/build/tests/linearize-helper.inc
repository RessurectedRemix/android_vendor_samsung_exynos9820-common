/* Prepare the linear layout and any replacement BO before changing the
 * resource. On failure, the caller writes back into the original tiled BO.
 * Do not change an externally visible or multi-plane resource in place.
 */
static bool
panfrost_linearize_tiled_resource(struct pipe_screen *screen,
                                  struct panfrost_resource *rsrc,
                                  const struct pipe_transfer *transfer)
{
   struct panfrost_device *dev = pan_device(screen);
   struct panfrost_resource linear = {.base = rsrc->base};
   struct panfrost_bo *old = rsrc->bo;
   struct panfrost_bo *bo = old;
   enum pipe_format format = rsrc->image.props.format;

   if (!panfrost_box_covers_resource(&rsrc->base, &transfer->box) ||
       rsrc->base.next || rsrc->separate_stencil || rsrc->shadow_image ||
       util_format_get_num_planes(format) != 1 ||
       (old->flags & (PAN_BO_SHARED | PAN_BO_GROWABLE)))
      return false;

   if (!panfrost_resource_try_setup(screen, &linear, DRM_FORMAT_MOD_LINEAR,
                                   format, 0))
      return false;

   if (linear.plane.layout.data_size_B > panfrost_bo_size(old)) {
      char *label = panfrost_resource_new_label(rsrc, DRM_FORMAT_MOD_LINEAR, NULL);
      if (!label)
         return false;

      uint32_t flags = old->flags & ~(PAN_BO_DELAY_MMAP | PAN_BO_INVISIBLE);
      bo = panfrost_bo_create(dev, linear.plane.layout.data_size_B, flags, label);
      if (!bo) {
         free(label);
         return false;
      }
   }

   pan_resource_afbcp_stop(rsrc);

   /* Commit the already validated layout, not the temporary plane pointer. */
   rsrc->base.compression_rate = linear.base.compression_rate;
   rsrc->modifier = linear.modifier;
   rsrc->modifier_constant = linear.modifier_constant;
   rsrc->image = linear.image;
   rsrc->plane = linear.plane;
   rsrc->image.planes[0] = &rsrc->plane;
   rsrc->plane.base = bo->ptr.gpu;

   if (bo != old) {
      if (rsrc->owns_label) {
         char *old_label = (char *)panfrost_bo_replace_label(
            old, "Discarded tiled streaming BO", false);
         free(old_label);
      }
      rsrc->bo = bo;
      rsrc->owns_label = true;
      pan_crc_state_set_ptr(&rsrc->crc_state, &bo->ptr);
      panfrost_bo_unreference(old);
   }
   return true;
}

