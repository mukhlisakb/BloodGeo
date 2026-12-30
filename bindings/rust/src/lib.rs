//! Safe Rust bindings over BloodGeo's stable C ABI (`libbloodgeo`).
//! Link against `libbloodgeo.a` / `libbloodgeo.so` / `libbloodgeo.dylib` built via:
//! `blood build bindings/c --emit staticlib -o libbloodgeo.a`

#[repr(C)]
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct BloodGeoCoord2D {
    pub x: f64,
    pub y: f64,
    pub status: i32,
}

extern "C" {
    pub fn bloodgeo_abi_version() -> u32;
    pub fn bloodgeo_transform_epsg_point(src_epsg: u32, dst_epsg: u32, x: f64, y: f64) -> BloodGeoCoord2D;
    pub fn bloodgeo_geodesic_distance_wgs84(lon1: f64, lat1: f64, lon2: f64, lat2: f64) -> f64;
    pub fn bloodgeo_orient2d(ax: f64, ay: f64, bx: f64, by: f64, cx: f64, cy: f64) -> i8;
    pub fn bloodgeo_ndvi_f32(nir: f32, red: f32, nodata: f32) -> f32;
    pub fn bloodgeo_hilbert_xy_to_d(order: u32, x: u32, y: u32) -> u64;
}

pub fn abi_version() -> (u8, u8, u8) {
    let raw = unsafe { bloodgeo_abi_version() };
    (((raw >> 16) & 0xFF) as u8, ((raw >> 8) & 0xFF) as u8, (raw & 0xFF) as u8)
}

pub fn transform_epsg_point(src_epsg: u32, dst_epsg: u32, x: f64, y: f64) -> Result<(f64, f64), i32> {
    let res = unsafe { bloodgeo_transform_epsg_point(src_epsg, dst_epsg, x, y) };
    if res.status == 0 {
        Ok((res.x, res.y))
    } else {
        Err(res.status)
    }
}

pub fn geodesic_distance_wgs84(lon1: f64, lat1: f64, lon2: f64, lat2: f64) -> Option<f64> {
    let d = unsafe { bloodgeo_geodesic_distance_wgs84(lon1, lat1, lon2, lat2) };
    if d >= 0.0 { Some(d) } else { None }
}

pub fn orient2d(ax: f64, ay: f64, bx: f64, by: f64, cx: f64, cy: f64) -> i8 {
    unsafe { bloodgeo_orient2d(ax, ay, bx, by, cx, cy) }
}
