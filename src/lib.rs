//! Independently authored, bounded, CPU-rendered cursor effects. No platform dependencies.
use std::collections::VecDeque;

const MAX_POINTS: usize = 192;
const MAX_PARTICLES: usize = 96;
const MAX_PIXELS: usize = 1_600_000;
const MAX_EDGE: i32 = 2048;
const PI: f32 = std::f32::consts::PI;

#[repr(C)]
#[derive(Clone, Copy, Debug)]
pub struct MtConfig {
    pub preset: u32,
    pub enabled: u32,
    pub trigger: u32,
    pub rgb: u32,
    pub duration: f32,
    pub width: f32,
    pub opacity: f32,
    pub glow: f32,
    pub emission: f32,
    pub particles: u32,
}
#[repr(C)]
pub struct MtFrame {
    pub x: i32,
    pub y: i32,
    pub width: u32,
    pub height: u32,
    pub pixels: *const u8,
}
#[derive(Clone, Copy, Debug)]
struct Sample { t: f64, x: f32, y: f32, speed: f32 }
#[derive(Clone, Copy)]
struct Particle { t: f64, x: f32, y: f32, vx: f32, vy: f32, radius: f32, life: f32 }
#[derive(Clone, Copy)]
struct Segment { a: (f32,f32), b: (f32,f32), r: f32, color: [u8;3], alpha: f32 }
pub struct MtEngine {
    config: MtConfig,
    path: VecDeque<Sample>,
    particles: VecDeque<Particle>,
    last: Option<Sample>,
    active_until: f64,
    turned: f32,
    direction: Option<f32>,
    emitted: f64,
    rng: u64,
    pixels: Vec<u8>,
    segments: Vec<Segment>,
}
fn finite(v: f32, fallback: f32, lo: f32, hi: f32) -> f32 {
    if v.is_finite() { v.clamp(lo,hi) } else { fallback }
}
fn ease(x:f32)->f32 { let x=x.clamp(0.,1.); x*x*(3.-2.*x) }
fn rgb(c:u32)->[u8;3] { [(c>>16) as u8,(c>>8) as u8,c as u8] }
fn rainbow(t:f64)->[u8;3] {
    let h=(t*3.33).rem_euclid(6.) as f32;
    let x=1.-((h%2.)-1.).abs();
    let (r,g,b)=match h as u32 {0=>(1.,x,0.),1=>(x,1.,0.),2=>(0.,1.,x),3=>(0.,x,1.),4=>(x,0.,1.),_=>(1.,0.,x)};
    [(r*190.+55.) as u8,(g*190.+55.) as u8,(b*190.+55.) as u8]
}
#[no_mangle]
pub extern "C" fn mt_preset(preset:u32)->MtConfig {
    let p=preset.min(7);
    let (rgb,duration,width,glow,emission,particles)=match p {
        0=>(0xff6b8e,0.27,8.,0.15,30.,1),
        1=>(0x65a8ff,0.32,4.,0.85,0.,0),
        2=>(0xf7c45c,0.55,3.,0.25,45.,1),
        3=>(0xffffff,0.18,3.,0.,0.,0),
        4=>(0xa78bfa,0.35,5.,0.2,0.,0),
        5=>(0x41566e,0.45,10.,0.15,12.,1),
        6=>(0xffffff,0.30,12.,0.,0.,0),
        _=>(0x70cfff,0.24,3.,0.5,0.,0),
    };
    MtConfig{preset:p,enabled:1,trigger:0,rgb,duration,width,opacity:0.85,glow,emission,particles}
}
impl MtEngine {
    fn new()->Self {
        Self {config:mt_preset(0),path:VecDeque::with_capacity(MAX_POINTS),particles:VecDeque::with_capacity(MAX_PARTICLES),
            last:None, active_until:0.,turned:0.,direction:None,emitted:-1.,rng:0x9238ab47d921b5d1,
            pixels:Vec::new(),segments:Vec::with_capacity(MAX_POINTS*4+MAX_PARTICLES*3)}
    }
    fn configure(&mut self, mut c:MtConfig) {
        c.preset=c.preset.min(7); c.enabled=u32::from(c.enabled!=0); c.trigger=c.trigger.min(2);
        c.rgb&=0xffffff; c.duration=finite(c.duration,0.27,0.08,1.2);
        c.width=finite(c.width,8.,1.,24.); c.opacity=finite(c.opacity,0.85,0.05,1.);
        c.glow=finite(c.glow,0.,0.,1.); c.emission=finite(c.emission,30.,0.,90.); c.particles=u32::from(c.particles!=0);
        self.config=c; self.clear();
    }
    fn clear(&mut self) { self.path.clear(); self.particles.clear(); self.last=None; self.active_until=0.; self.turned=0.; self.direction=None; self.emitted=-1.; }
    fn random(&mut self)->f32 {
        self.rng^=self.rng<<13; self.rng^=self.rng>>7; self.rng^=self.rng<<17;
        ((self.rng>>40) as f32)/16777216.
    }
    fn prune(&mut self,t:f64) {
        let duration=self.config.duration as f64;
        while self.path.front().is_some_and(|s|t-s.t>duration){ self.path.pop_front(); }
        self.particles.retain(|p|t-p.t<p.life as f64);
    }
    fn moved(&mut self,t:f64,x:f32,y:f32) {
        if self.config.enabled==0 || !t.is_finite() || !x.is_finite() || !y.is_finite() || x.abs()>1e6 || y.abs()>1e6{return}
        let mut sample=Sample{t,x,y,speed:0.};
        if let Some(last)=self.last {
            let dt=t-last.t;
            if dt<=0. {return}
            let dx=x-last.x; let dy=y-last.y; let distance=dx.hypot(dy);
            if distance<0.1 {return}
            if dt>0.30 || distance>480. {
                self.clear();
            } else {
                sample.speed=distance/(dt.max(0.001) as f32);
                let a=dy.atan2(dx);
                if let Some(prev)=self.direction {
                    let delta=(a-prev+PI).rem_euclid(2.*PI)-PI;
                    self.turned=(self.turned*(-dt as f32/0.32).exp()+delta.abs()).min(12.);
                }
                self.direction=Some(a);
                let trigger=match self.config.trigger {0=>true,1=>sample.speed>1150.,_=>self.turned>3.6 && sample.speed>280.};
                if trigger {self.active_until=t+0.40;}
                if self.config.trigger==0 || t<=self.active_until {
                    if self.path.is_empty(){self.path.push_back(last);}
                    if self.config.particles!=0 && self.config.emission>0. && t-self.emitted>=1./self.config.emission as f64 {
                        self.emitted=t;
                        let a=a+PI+(self.random()-0.5)*1.9;
                        let speed=30.+self.random()*100.;
                        let life=0.35+self.random()*0.45;
                        let radius=0.8+self.random()*self.config.width.min(10.)*0.24;
                        if self.particles.len()==MAX_PARTICLES {self.particles.pop_front();}
                        self.particles.push_back(Particle{t,x,y,vx:a.cos()*speed,vy:a.sin()*speed,radius,life});
                    }
                    // Coalesce subpixel motion; the latest endpoint remains current.
                    if self.path.back().is_some_and(|q|t-q.t<0.004 && (x-q.x).hypot(y-q.y)<2.) && self.path.len()>1 {self.path.pop_back();}
                    if self.path.len()==MAX_POINTS{self.path.pop_front();}
                    self.path.push_back(sample);
                }
            }
        }
        self.last=Some(sample);
        self.prune(t);
    }
    fn alive(&self,t:f64)->bool {
        self.config.enabled!=0 && (self.path.back().is_some_and(|s| t-s.t<self.config.duration as f64) ||
            self.particles.iter().any(|p|t-p.t<p.life as f64))
    }
    fn make_segments(&mut self,t:f64) {
        self.segments.clear();
        let c=self.config;
        let color=rgb(c.rgb);
        let mut prev:Option<Sample>=None;
        let mut last_ghost:Option<Sample>=None;
        for &p in &self.path {
            let freshness=(1.-((t-p.t)/c.duration as f64) as f32).clamp(0.,1.);
            let alpha=ease(freshness)*c.opacity;
            if c.preset==6 {
                if last_ghost.is_some_and(|q| p.t-q.t<0.025 || (p.x-q.x).hypot(p.y-q.y)<9.) {continue}
                last_ghost=Some(p);
                let s=(0.65+0.35*freshness)*c.width/12.;
                let outline=[(0.,0.),(0.6,15.),(4.8,10.8),(9.2,17.),(11.5,15.4),(7.4,9.3),(13.,8.),(0.,0.)];
                for q in outline.windows(2) {
                    self.segments.push(Segment{a:(p.x+q[0].0*s,p.y+q[0].1*s),b:(p.x+q[1].0*s,p.y+q[1].1*s),r:0.85*s,color,alpha:alpha*0.66});
                }
            } else if c.preset!=2 {
                if let Some(q)=prev {
                    let mut a=(q.x,q.y); let mut b=(p.x,p.y);
                    let mut radius=(c.width/2.)*freshness.powf(if c.preset==0 {2.2}else{0.8}).max(0.08);
                    if c.preset==5 {radius*=1.4-(p.speed/1800.).min(0.95);}
                    if c.preset==7 {
                        let offset=|s:Sample| {let phase=(s.t*1237.).sin() as f32; (s.x+phase*2.8,s.y+phase*1.8)};
                        a=offset(q); b=offset(p);
                    }
                    let col=if c.preset==4 {rainbow(p.t)}else{color};
                    if c.glow>0.01 {
                        for (scale,strength) in [(3.,0.055),(1.85,0.14)] {
                            self.segments.push(Segment{a,b,r:radius*scale+1.,color:col,alpha:alpha*c.glow*strength});
                        }
                    }
                    self.segments.push(Segment{a,b,r:radius.max(0.35),color:col,alpha});
                    if c.preset==0 && freshness>0.60 {
                        self.segments.push(Segment{a,b,r:(radius*0.38).max(0.35),color:[255,235,241],alpha:alpha*0.48});
                    }
                }
            }
            prev=Some(p);
        }
        for p in &self.particles {
            let age=((t-p.t) as f32).max(0.);
            let f=(1.-age/p.life).clamp(0.,1.);
            let move_by=(1.-(-5.*age).exp())/5.;
            let center=(p.x+p.vx*move_by,p.y+p.vy*move_by);
            let r=p.radius*(0.5+0.5*f);
            let color=if c.preset==4 {rainbow(p.t)}else{color};
            if c.preset==2 && p.radius>1.7 {
                self.segments.push(Segment{a:(center.0-r*1.6,center.1),b:(center.0+r*1.6,center.1),r:r*0.27,color,alpha:c.opacity*f});
                self.segments.push(Segment{a:(center.0,center.1-r*1.6),b:(center.0,center.1+r*1.6),r:r*0.27,color,alpha:c.opacity*f});
            } else {
                self.segments.push(Segment{a:center,b:center,r:if c.preset==5 {r*(1.+age)}else{r},color,alpha:c.opacity*f*0.8});
            }
        }
    }
    fn render(&mut self,t:f64)->Option<MtFrame> {
        if !t.is_finite(){return None}
        self.prune(t);
        if !self.alive(t){return None}
        self.make_segments(t);
        if self.segments.is_empty(){return None}
        let mut x0=i32::MAX;let mut y0=i32::MAX;let mut x1=i32::MIN;let mut y1=i32::MIN;
        for s in &self.segments {
            let r=s.r+2.;
            x0=x0.min((s.a.0.min(s.b.0)-r).floor() as i32);
            y0=y0.min((s.a.1.min(s.b.1)-r).floor() as i32);
            x1=x1.max((s.a.0.max(s.b.0)+r).ceil() as i32);
            y1=y1.max((s.a.1.max(s.b.1)+r).ceil() as i32);
        }
        let w=x1-x0;let h=y1-y0;
        if w<=0||h<=0||w>MAX_EDGE||h>MAX_EDGE||w as usize*h as usize>MAX_PIXELS {self.clear();return None}
        let n=w as usize*h as usize*4;
        self.pixels.resize(n,0);self.pixels.fill(0);
        for s in &self.segments {
            let r=s.r+1.;
            let l=((s.a.0.min(s.b.0)-r).floor() as i32-x0).clamp(0,w);
            let top=((s.a.1.min(s.b.1)-r).floor() as i32-y0).clamp(0,h);
            let right=((s.a.0.max(s.b.0)+r).ceil() as i32-x0).clamp(0,w);
            let bottom=((s.a.1.max(s.b.1)+r).ceil() as i32-y0).clamp(0,h);
            let dx=s.b.0-s.a.0;let dy=s.b.1-s.a.1;let len2=dx*dx+dy*dy;
            for yy in top..bottom {for xx in l..right {
                let px=(xx+x0) as f32+0.5-s.a.0;let py=(yy+y0) as f32+0.5-s.a.1;
                let u=if len2>0.001{((px*dx+py*dy)/len2).clamp(0.,1.)}else{0.};
                let d2=(px-u*dx).powi(2)+(py-u*dy).powi(2);
                if d2>r*r {continue}
                let coverage=(s.r+0.5-d2.sqrt()).clamp(0.,1.);
                let alpha=(coverage*s.alpha*255.) as u32;
                if alpha==0{continue}
                let k=(yy as usize*w as usize+xx as usize)*4;
                for j in 0..3 {
                    self.pixels[k+j]=((s.color[2-j] as u32*alpha+self.pixels[k+j] as u32*(255-alpha)+127)/255) as u8;
                }
                self.pixels[k+3]=(alpha+(self.pixels[k+3] as u32*(255-alpha)+127)/255) as u8;
            }}
        }
        Some(MtFrame{x:x0,y:y0,width:w as u32,height:h as u32,pixels:self.pixels.as_ptr()})
    }
}
#[no_mangle] pub extern "C" fn mt_create()->*mut MtEngine {Box::into_raw(Box::new(MtEngine::new()))}
#[no_mangle] pub unsafe extern "C" fn mt_destroy(e:*mut MtEngine){if !e.is_null(){drop(Box::from_raw(e));}}
#[no_mangle] pub unsafe extern "C" fn mt_configure(e:*mut MtEngine,c:MtConfig){if let Some(e)=e.as_mut(){e.configure(c);}}
#[no_mangle] pub unsafe extern "C" fn mt_clear(e:*mut MtEngine){if let Some(e)=e.as_mut(){e.clear();}}
#[no_mangle] pub unsafe extern "C" fn mt_move(e:*mut MtEngine,t:f64,x:f32,y:f32){if let Some(e)=e.as_mut(){e.moved(t,x,y);}}
#[no_mangle] pub unsafe extern "C" fn mt_alive(e:*const MtEngine,t:f64)->i32{e.as_ref().map_or(0,|e|i32::from(e.alive(t)))}
#[no_mangle] pub unsafe extern "C" fn mt_render(e:*mut MtEngine,t:f64,out:*mut MtFrame)->i32{
    if let (Some(e),Some(out))=(e.as_mut(),out.as_mut()){if let Some(f)=e.render(t){*out=f;return 1}}
    0
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test] fn eight_presets_render_and_expire() {
        for id in 0..8 {
            let mut e=MtEngine::new();e.configure(mt_preset(id));
            for i in 0..60{e.moved(1.+i as f64*0.008,40.+i as f32*3.,80.+(i as f32*0.2).sin()*18.);}
            assert!(e.render(1.48).is_some(),"preset {id}");
            assert!(e.pixels.chunks_exact(4).any(|p|p[3]>0),"preset {id}");
            assert!(!e.alive(3.)); assert!(e.render(3.).is_none());
        }
    }
    #[test] fn input_is_bounded_and_invalid_settings_are_sanitized() {
        let mut e=MtEngine::new();let mut c=mt_preset(0);c.duration=f32::NAN;c.width=999.;e.configure(c);
        assert_eq!(e.config.width,24.);assert_eq!(e.config.duration,0.27);
        for i in 0..5000 {e.moved(1.+i as f64*0.001, (i%300) as f32,0.);}
        assert!(e.path.len()<=MAX_POINTS);assert!(e.particles.len()<=MAX_PARTICLES);
        e.moved(9.,f32::NAN,1.);e.clear();assert!(!e.alive(9.));
    }
    #[test] fn disabled_and_fast_trigger() {
        let mut e=MtEngine::new();let mut c=mt_preset(3);c.trigger=1;e.configure(c);
        e.moved(1.,0.,0.);e.moved(1.1,2.,0.);assert!(!e.alive(1.1));
        e.moved(1.11,40.,0.);assert!(e.alive(1.11));
        c.enabled=0;e.configure(c);e.moved(2.,1.,1.);assert!(!e.alive(2.));
    }
}
