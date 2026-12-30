#include <math.h>

double geo_c_haversine_m(double lat1_deg, double lon1_deg, double lat2_deg, double lon2_deg) {
    const double R = 6371008.8;
    const double deg2rad = 3.14159265358979323846 / 180.0;
    double dlat = (lat2_deg - lat1_deg) * deg2rad;
    double dlon = (lon2_deg - lon1_deg) * deg2rad;
    double a1 = lat1_deg * deg2rad;
    double a2 = lat2_deg * deg2rad;
    double s1 = sin(dlat * 0.5);
    double s2 = sin(dlon * 0.5);
    double h = s1 * s1 + cos(a1) * cos(a2) * s2 * s2;
    return 2.0 * R * asin(sqrt(h));
}
