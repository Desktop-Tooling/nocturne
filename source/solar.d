module solar;

import std.datetime : Date;
import std.math : acos, isClose, PI, sin, tan;

/// Approximate solar cycle times in local clock hours [0, 24).
struct SolarResult
{
	double sunrise; // hours from local midnight
	double sunset; // hours from local midnight
	double declination; // solar declination in degrees
	bool polarDay;
	bool polarNight;
}

/// Current night progress derived from solar sunrise/sunset.
struct NightProgress
{
	bool isDay;
	double totalNightHours;
	double elapsedHours;
	double remainingHours;
	double percentConsumed;
}

/// Normalize an hour value into [0, 24).
double normalizeHour(double h) pure nothrow @nogc
{
	double r = h % 24.0;
	return r < 0.0 ? r + 24.0 : r;
}

/// Calculate approximate sunrise, sunset, and solar declination for a location and date.
/// `utcOffsetHours` is the local timezone offset from UTC (e.g. -6.0 for CST, -5.0 for CDT).
/// Because both local wall-clock time and `solarNoon` shift identically with `utcOffsetHours`,
/// elapsed and remaining night durations remain invariant to Daylight Saving Time.
SolarResult calculateSolar(double lat, double lon, Date date, double utcOffsetHours = 0.0) pure nothrow @nogc
{
	int dayOfYear = date.dayOfYear;
	double decl = 23.45 * sin((360.0 / 365.0 * (dayOfYear - 81)) * PI / 180.0);
	double latRad = lat * PI / 180.0;
	double declRad = decl * PI / 180.0;
	double cosOmega = -tan(latRad) * tan(declRad);

	bool polarDay = false;
	bool polarNight = false;
	double omega;
	if (cosOmega <= -1.0)
	{
		omega = PI;
		polarDay = true;
	}
	else if (cosOmega >= 1.0)
	{
		omega = 0.0;
		polarNight = true;
	}
	else
	{
		omega = acos(cosOmega);
	}

	double omegaDegrees = omega * 180.0 / PI;
	double halfDayHours = omegaDegrees / 15.0;
	double solarNoon = 12.0 + utcOffsetHours - (lon / 15.0);
	double sunrise = normalizeHour(solarNoon - halfDayHours);
	double sunset = normalizeHour(solarNoon + halfDayHours);
	return SolarResult(sunrise, sunset, decl, polarDay, polarNight);
}

/// Compute whether `currentHour` (in [0, 24)) is daytime and how much of the night has elapsed.
NightProgress computeNightProgress(SolarResult solar, double currentHour) pure nothrow @nogc
{
	currentHour = normalizeHour(currentHour);

	if (solar.polarDay)
		return NightProgress(true, 0.0, 0.0, 0.0, 0.0);

	if (solar.polarNight)
		return NightProgress(false, 24.0, currentHour, 24.0 - currentHour, 100.0 * currentHour / 24.0);

	bool isDay;
	double totalNight;
	if (solar.sunrise <= solar.sunset)
	{
		isDay = (currentHour >= solar.sunrise && currentHour <= solar.sunset);
		totalNight = (24.0 - solar.sunset) + solar.sunrise;
	}
	else
	{
		// Daylight wraps across local midnight (extreme timezone offset)
		isDay = (currentHour >= solar.sunrise || currentHour <= solar.sunset);
		totalNight = solar.sunrise - solar.sunset;
	}

	if (isDay || totalNight <= 0.0)
		return NightProgress(true, totalNight, 0.0, totalNight, 0.0);

	double elapsed;
	if (solar.sunrise <= solar.sunset)
	{
		if (currentHour >= solar.sunset)
			elapsed = currentHour - solar.sunset;
		else
			elapsed = (24.0 - solar.sunset) + currentHour;
	}
	else
	{
		elapsed = currentHour - solar.sunset;
	}

	if (elapsed < 0.0)
		elapsed = 0.0;
	if (elapsed > totalNight)
		elapsed = totalNight;

	double remaining = totalNight - elapsed;
	double pct = 100.0 * elapsed / totalNight;
	return NightProgress(false, totalNight, elapsed, remaining, pct);
}

unittest
{
	// Equinox at London (lat ~51.5, lon ~0, UTC+0): sunrise ~6:00, sunset ~18:00
	auto eq = calculateSolar(51.5074, 0.0, Date(2026, 3, 22), 0.0);
	assert(!eq.polarDay && !eq.polarNight);
	assert(isClose(eq.sunrise, 6.0, 0.1));
	assert(isClose(eq.sunset, 18.0, 0.1));

	// Halfway through night (midnight) should be ~50% consumed, ~6h remaining
	auto midNight = computeNightProgress(eq, 0.0);
	assert(!midNight.isDay);
	assert(isClose(midNight.percentConsumed, 50.0, 1.0));
	assert(isClose(midNight.remainingHours, 6.0, 0.2));

	// Midday should report daylight
	auto noon = computeNightProgress(eq, 12.0);
	assert(noon.isDay);

	// DST invariance: shifting timezone +1h and wall-clock +1h keeps night progress identical
	auto cst = calculateSolar(30.2672, -97.7431, Date(2026, 11, 1), -6.0);
	auto cdt = calculateSolar(30.2672, -97.7431, Date(2026, 11, 1), -5.0);
	auto pCst = computeNightProgress(cst, 22.0);
	auto pCdt = computeNightProgress(cdt, 23.0);
	assert(!pCst.isDay && !pCdt.isDay);
	assert(isClose(pCst.elapsedHours, pCdt.elapsedHours, 1e-6));
	assert(isClose(pCst.remainingHours, pCdt.remainingHours, 1e-6));
	assert(isClose(pCst.percentConsumed, pCdt.percentConsumed, 1e-6));

	// Polar day and polar night do not divide by zero
	auto summerArctic = calculateSolar(80.0, 0.0, Date(2026, 6, 21), 0.0);
	assert(summerArctic.polarDay);
	auto pDay = computeNightProgress(summerArctic, 12.0);
	assert(pDay.isDay);

	auto winterArctic = calculateSolar(80.0, 0.0, Date(2026, 12, 21), 0.0);
	assert(winterArctic.polarNight);
	auto pNight = computeNightProgress(winterArctic, 12.0);
	assert(!pNight.isDay);
	assert(isClose(pNight.percentConsumed, 50.0, 1e-6));
}
