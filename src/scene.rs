//! The sea as one window draws it. Everything is worked out in the shader.

use crate::gpu::Gpu;
use crate::options::Options;
use bytemuck::{Pod, Zeroable};

/// The time between frames, in seconds.
pub const STEP: f32 = 1.0 / 60.0;
/// How long the picture takes to fade once its time is up.
const FADE_OUT: f32 = 20.0;
/// How long it takes to come up from black when it starts, so that it does not flash on.
const FADE_IN: f32 = 2.0;
/// How bright the picture has become by the time it starts to fade, having dimmed slowly from
/// the half way point.
const DIMMED: f32 = 0.6;

#[repr(C)]
#[derive(Clone, Copy, Pod, Zeroable)]
struct Uniforms {
    res: [f32; 2],
    time: f32,
    world: f32,
    fade: f32,
    pace: f32,
    offset: [f32; 2],
    scale: f32,
    jellies: f32,
    whale_every: f32,
    colors: u32,
}

/// Where a screen sits in the water that all of them show.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Place {
    /// Its centre from the main screen's, in main screen heights, y up.
    pub offset: [f32; 2],
    /// Its height relative to the main screen's.
    pub scale: f32,
}

impl Place {
    pub const MAIN: Self = Self {
        offset: [0.0, 0.0],
        scale: 1.0,
    };

    /// From the desktop rectangles of the main screen and this one: left, top, right, bottom.
    pub fn of(main: [i32; 4], here: [i32; 4]) -> Self {
        let centre = |r: [i32; 4]| ((r[0] + r[2]) as f32 / 2.0, (r[1] + r[3]) as f32 / 2.0);
        let (a, b) = (centre(main), centre(here));
        let height = (main[3] - main[1]).max(1) as f32;
        Self {
            offset: [(b.0 - a.0) / height, (a.1 - b.1) / height],
            scale: (here[3] - here[1]) as f32 / height,
        }
    }
}

fn smooth(from: f32, to: f32, x: f32) -> f32 {
    let k = ((x - from) / (to - from)).clamp(0.0, 1.0);
    k * k * (3.0 - 2.0 * k)
}

/// How bright the picture is, from 0 to 1. It comes up from black, and if it is to go dark after
/// `dark_after` seconds it dims slowly from the half way point, then fades out, so that nothing
/// burns into the display. None means that it never goes dark, or dims.
pub fn brightness(seconds: f32, dark_after: Option<f32>) -> f32 {
    let rise = smooth(0.0, FADE_IN, seconds);
    let Some(end) = dark_after else {
        return rise;
    };
    let dim =
        1.0 - (1.0 - DIMMED) * smooth(end / 2.0, (end - FADE_OUT).max(end / 2.0 + 1.0), seconds);
    rise * dim * ((end - seconds) / FADE_OUT).clamp(0.0, 1.0)
}

pub struct Scene {
    pipeline: wgpu::RenderPipeline,
    uniforms: wgpu::Buffer,
    group: wgpu::BindGroup,
    world: f32,
    place: Place,
    pace: f32,
    jellies: f32,
    whale_every: f32,
    colors: u32,
}

impl Scene {
    pub fn new(
        gpu: &Gpu,
        options: &Options,
        format: wgpu::TextureFormat,
        world: u64,
        place: Place,
    ) -> Self {
        let device = &gpu.device;
        let shader = device.create_shader_module(wgpu::include_wgsl!("deepsea.wgsl"));
        let pipeline = device.create_render_pipeline(&wgpu::RenderPipelineDescriptor {
            label: Some("deep sea"),
            layout: None,
            vertex: wgpu::VertexState {
                module: &shader,
                entry_point: Some("vs"),
                compilation_options: Default::default(),
                buffers: &[],
            },
            primitive: Default::default(),
            depth_stencil: None,
            multisample: Default::default(),
            fragment: Some(wgpu::FragmentState {
                module: &shader,
                entry_point: Some("fs"),
                compilation_options: Default::default(),
                targets: &[Some(format.into())],
            }),
            multiview_mask: None,
            cache: None,
        });
        let uniforms = device.create_buffer(&wgpu::BufferDescriptor {
            label: Some("uniforms"),
            size: size_of::<Uniforms>() as u64,
            usage: wgpu::BufferUsages::UNIFORM | wgpu::BufferUsages::COPY_DST,
            mapped_at_creation: false,
        });
        let group = device.create_bind_group(&wgpu::BindGroupDescriptor {
            label: None,
            layout: &pipeline.get_bind_group_layout(0),
            entries: &[wgpu::BindGroupEntry {
                binding: 0,
                resource: uniforms.as_entire_binding(),
            }],
        });
        Self {
            pipeline,
            uniforms,
            group,
            world: (world % 997) as f32,
            place,
            pace: options.pace(),
            jellies: options.jellies(),
            whale_every: options.whale_period(),
            colors: options.palette(),
        }
    }

    /// Draws the moment `time` seconds in, at a brightness from 0 to 1.
    pub fn draw(
        &self,
        gpu: &Gpu,
        target: &wgpu::TextureView,
        (width, height): (u32, u32),
        time: f32,
        brightness: f32,
    ) {
        let uniforms = Uniforms {
            res: [width as f32, height as f32],
            time,
            world: self.world,
            fade: brightness,
            pace: self.pace,
            offset: self.place.offset,
            scale: self.place.scale,
            jellies: self.jellies,
            whale_every: self.whale_every,
            colors: self.colors,
        };
        gpu.queue
            .write_buffer(&self.uniforms, 0, bytemuck::bytes_of(&uniforms));
        let mut encoder = gpu.device.create_command_encoder(&Default::default());
        {
            let mut pass = encoder.begin_render_pass(&wgpu::RenderPassDescriptor {
                label: None,
                color_attachments: &[Some(wgpu::RenderPassColorAttachment {
                    view: target,
                    depth_slice: None,
                    resolve_target: None,
                    ops: wgpu::Operations {
                        load: wgpu::LoadOp::Clear(wgpu::Color::BLACK),
                        store: wgpu::StoreOp::Store,
                    },
                })],
                depth_stencil_attachment: None,
                timestamp_writes: None,
                occlusion_query_set: None,
                multiview_mask: None,
            });
            pass.set_pipeline(&self.pipeline);
            pass.set_bind_group(0, &self.group, &[]);
            // Once dark, the cleared black frame is all that is needed.
            if brightness > 0.0 {
                pass.draw(0..3, 0..1);
            }
        }
        gpu.queue.submit([encoder.finish()]);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_monitor_stacked_above_is_one_screen_up() {
        let main = [0, 0, 3440, 1440];
        assert_eq!(Place::of(main, main), Place::MAIN);
        let above = Place::of(main, [0, -1440, 3440, 0]);
        assert_eq!((above.offset, above.scale), ([0.0, 1.0], 1.0));
    }

    #[test]
    fn comes_up_from_black() {
        assert_eq!(brightness(0.0, None), 0.0);
        assert_eq!(brightness(FADE_IN, None), 1.0);
        assert_eq!(brightness(1e6, None), 1.0);
    }

    #[test]
    fn dims_slowly_and_goes_dark_only_when_asked() {
        let end = Some(900.0);
        assert_eq!(brightness(10.0, end), 1.0);
        assert_eq!(brightness(450.0, end), 1.0);
        let midway = brightness(665.0, end);
        assert!(midway > DIMMED && midway < 1.0, "{midway}");
        // Fully dimmed as the fade out begins, and half of that half way through it.
        assert!((brightness(880.0, end) - DIMMED).abs() < 1e-4);
        assert!((brightness(890.0, end) - DIMMED / 2.0).abs() < 1e-4);
        assert_eq!(brightness(1000.0, end), 0.0);
    }
}
