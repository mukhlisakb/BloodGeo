"""Thin Python ctypes wrapper over BloodGeo's native C ABI (`libbloodgeo.dylib` / `libbloodgeo.so`)."""

from __future__ import annotations

import ctypes
from pathlib import Path


class BloodGeoCoord2D(ctypes.Structure):
    _fields_ = [
        ("x", ctypes.c_double),
        ("y", ctypes.c_double),
        ("status", ctypes.c_int32),
    ]


class BloodGeoLib:
    """Loads a compiled BloodGeo cdylib (`blood build bindings/c --emit cdylib -o libbloodgeo.dylib`)."""

    def __init__(self, lib_path: str | Path) -> None:
        self._lib = ctypes.CDLL(str(lib_path))

        self._lib.bloodgeo_abi_version.argtypes = []
        self._lib.bloodgeo_abi_version.restype = ctypes.c_uint32

        self._lib.bloodgeo_transform_epsg_point.argtypes = [
            ctypes.c_uint32,
            ctypes.c_uint32,
            ctypes.c_double,
            ctypes.c_double,
        ]
        self._lib.bloodgeo_transform_epsg_point.restype = BloodGeoCoord2D

        self._lib.bloodgeo_geodesic_distance_wgs84.argtypes = [
            ctypes.c_double,
            ctypes.c_double,
            ctypes.c_double,
            ctypes.c_double,
        ]
        self._lib.bloodgeo_geodesic_distance_wgs84.restype = ctypes.c_double

        self._lib.bloodgeo_orient2d.argtypes = [ctypes.c_double] * 6
        self._lib.bloodgeo_orient2d.restype = ctypes.c_int8

        self._lib.bloodgeo_ndvi_f32.argtypes = [ctypes.c_float, ctypes.c_float, ctypes.c_float]
        self._lib.bloodgeo_ndvi_f32.restype = ctypes.c_float

        self._lib.bloodgeo_hilbert_xy_to_d.argtypes = [ctypes.c_uint32, ctypes.c_uint32, ctypes.c_uint32]
        self._lib.bloodgeo_hilbert_xy_to_d.restype = ctypes.c_uint64

    def abi_version(self) -> tuple[int, int, int]:
        raw = int(self._lib.bloodgeo_abi_version())
        return ((raw >> 16) & 0xFF, (raw >> 8) & 0xFF, raw & 0xFF)

    def transform_point(self, src_epsg: int, dst_epsg: int, x: float, y: float) -> tuple[float, float]:
        res = self._lib.bloodgeo_transform_epsg_point(src_epsg, dst_epsg, x, y)
        if res.status != 0:
            raise ValueError(f"BloodGeo transform failed (status={res.status}) for EPSG:{src_epsg} -> EPSG:{dst_epsg}")
        return (float(res.x), float(res.y))

    def geodesic_distance_wgs84(self, lon1: float, lat1: float, lon2: float, lat2: float) -> float:
        d = float(self._lib.bloodgeo_geodesic_distance_wgs84(lon1, lat1, lon2, lat2))
        if d < 0.0:
            raise ValueError("BloodGeo geodesic_distance_wgs84 failed on invalid coordinates")
        return d

    def orient2d(self, ax: float, ay: float, bx: float, by: float, cx: float, cy: float) -> int:
        return int(self._lib.bloodgeo_orient2d(ax, ay, bx, by, cx, cy))

    def ndvi_f32(self, nir: float, red: float, nodata: float = -9999.0) -> float:
        return float(self._lib.bloodgeo_ndvi_f32(nir, red, nodata))

    def hilbert_xy_to_d(self, order: int, x: int, y: int) -> int:
        return int(self._lib.bloodgeo_hilbert_xy_to_d(order, x, y))
