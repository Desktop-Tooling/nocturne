import app_essentials;
import dlangui;
import solar;
import std.algorithm : min;
import std.conv : to;
import std.datetime : Clock, Date;
import std.math : cos, PI, sin;
import std.process : browse;
import std.string : strip;

mixin APP_ENTRY_POINT;

enum string APP_NAME = "Nocturne";
enum string APP_VERSION = strip(import("version.txt"));

class SunMoonWidget : Widget
{
	double latitude = 51.5074; // London
	double longitude = 0.1278;
	bool showLocation = true;

	this(string ID)
	{
		super(ID);
	}

	override void onDraw(DrawBuf buf)
	{
		if (visibility != Visibility.Visible)
			return;
		super.onDraw(buf);
		Rect rc = _pos;
		applyMargins(rc);
		applyPadding(rc);

		int centerX = rc.left + rc.width / 2;
		int centerY = rc.top + rc.height / 2;
		int radius = min(rc.width, rc.height) / 2 - 40;
		if (radius < 10)
			return;

		auto now = Clock.currTime();
		double currentHour = now.hour + now.minute / 60.0 + now.second / 3600.0;
		double utcOffsetHours = now.utcOffset.total!"seconds" / 3600.0;
		auto solarData = calculateSolar(latitude, longitude, cast(Date) now, utcOffsetHours);
		auto progress = computeNightProgress(solarData, currentHour);

		// Colors
		uint colorSkyDay = 0xFF1E90FF;
		uint colorSkyNight = 0xFF000022;
		uint colorNightArc = 0xFF483D8B; // Dark Slate Blue
		uint colorNightConsumed = 0xFF9370DB; // Medium Purple
		uint colorSun = 0xFFFFD700;
		uint colorMoon = 0xFFE6E6FA;

		bool isDay = progress.isDay;
		uint bgColor = isDay ? colorSkyDay : colorSkyNight;
		buf.drawEllipseF(centerX, centerY, radius, radius, 1, bgColor, bgColor);

		double hourToAngle(double h)
		{
			return (h / 24.0) * 2.0 * PI - PI / 2.0;
		}

		// Draw Night Arc (from sunset to sunrise)
		if (!solarData.polarDay)
		{
			double span = solarData.polarNight ? 24.0 : progress.totalNightHours;
			double startHour = solarData.polarNight ? 0.0 : solarData.sunset;
			for (double offset = 0.0; offset < span; offset += 0.1)
			{
				double stepEnd = offset + 0.1 > span ? span : offset + 0.1;
				double ang1 = hourToAngle(normalizeHour(startHour + offset));
				double ang2 = hourToAngle(normalizeHour(startHour + stepEnd));
				int x1 = cast(int)(centerX + radius * cos(ang1));
				int y1 = cast(int)(centerY + radius * sin(ang1));
				int x2 = cast(int)(centerX + radius * cos(ang2));
				int y2 = cast(int)(centerY + radius * sin(ang2));
				bool consumed = (!isDay && offset < progress.elapsedHours);
				uint color = consumed ? colorNightConsumed : colorNightArc;
				buf.drawLine(Point(x1, y1), Point(x2, y2), color);
			}
		}

		// 24-hour markers
		for (int i = 0; i < 24; i++)
		{
			double ang = (i / 24.0) * 2.0 * PI - PI / 2.0;
			float innerR = radius - (i % 6 == 0 ? 12 : 6);
			int x1 = cast(int)(centerX + innerR * cos(ang));
			int y1 = cast(int)(centerY + innerR * sin(ang));
			int x2 = cast(int)(centerX + radius * cos(ang));
			int y2 = cast(int)(centerY + radius * sin(ang));
			buf.drawLine(Point(x1, y1), Point(x2, y2), i % 6 == 0 ? 0xFFFFFFFF : 0xFF666666);
		}

		// Sun & Moon
		double sunAng = hourToAngle(currentHour);
		int orbitR = radius > 55 ? radius - 50 : radius / 2;
		int sunX = cast(int)(centerX + orbitR * cos(sunAng));
		int sunY = cast(int)(centerY + orbitR * sin(sunAng));
		if (isDay)
			buf.drawEllipseF(sunX, sunY, 15, 15, 0, 0, colorSun);
		else
			buf.drawEllipseF(sunX, sunY, 8, 8, 0, 0, 0xFF333300);

		double moonAng = sunAng + PI;
		int moonX = cast(int)(centerX + orbitR * cos(moonAng));
		int moonY = cast(int)(centerY + orbitR * sin(moonAng));
		buf.drawEllipseF(moonX, moonY, 12, 12, 0, 0, colorMoon);

		// Current Time Indicator
		double indAng = hourToAngle(currentHour);
		int indX = cast(int)(centerX + radius * cos(indAng));
		int indY = cast(int)(centerY + radius * sin(indAng));
		buf.drawLine(Point(centerX, centerY), Point(indX, indY), 0xFFFF4500);
		buf.drawEllipseF(indX, indY, 6, 6, 0, 0, 0xFFFF4500);

		FontRef fnt = font;
		if (fnt.isNull)
			fnt = FontManager.instance.getFont(14, FontWeight.Normal, false, FontFamily.SansSerif, "Arial");

		int ty = centerY + radius + 10;
		if (!isDay)
		{
			dstring progressStr = ("Night Progress: " ~ to!string(
					cast(int) progress.percentConsumed) ~ "%").to!dstring;
			fnt.drawText(buf, centerX - 55, ty, progressStr, 0xFFFFFFFF);
			ty += 20;
			int remH = cast(int) progress.remainingHours;
			int remM = cast(int)((progress.remainingHours - remH) * 60.0);
			dstring remStr = ("Remaining: " ~ to!string(remH) ~ "h " ~ to!string(remM) ~ "m")
				.to!dstring;
			fnt.drawText(buf, centerX - 55, ty, remStr, 0xFFAAAAFF);
		}
		else
		{
			fnt.drawText(buf, centerX - 40, ty, "Daylight"d, 0xFFFFFF00);
		}

		if (showLocation)
		{
			dstring locStr = ("Lat: " ~ to!string(latitude) ~ " Lon: " ~ to!string(longitude))
				.to!dstring;
			fnt.drawText(buf, centerX - 60, centerY - radius - 25, locStr, 0xFF666666);
		}
	}
}

class MainView : VerticalLayout
{
	private SunMoonWidget _widget;
	private ScrollWidget _settingsPanel;
	private EditLine _latEdit;
	private EditLine _lonEdit;
	private CheckBox _showLocCheck;
	private int _dragStartX;
	private int _dragStartY;
	private AppEssentials _essentials;

	AppEssentials ensureEssentials()
	{
		if (_essentials !is null)
			return _essentials;
		BuildInfo info;
		info.appId = "nocturne";
		info.appName = APP_NAME;
		info.appVersion = APP_VERSION;
		info.toolkit = "D + dlangui";
		info.repoSlug = "Desktop-Tooling/nocturne";
		info.wingetId = "DesktopTooling.Nocturne";
		info.issuesUrl = "https://github.com/Desktop-Tooling/nocturne/issues";
		_essentials = new AppEssentials(info, false);
		_essentials.onRequestQuit = () {
			if (window !is null)
				window.close();
		};
		return _essentials;
	}

	this()
	{
		super("main_view");
		layoutWidth(FILL_PARENT).layoutHeight(FILL_PARENT).backgroundColor(0xFF0A0A0A);

		auto header = new HorizontalLayout();
		header.layoutWidth(FILL_PARENT).layoutHeight(WRAP_CONTENT);
		header.addChild(new HSpacer().layoutWidth(FILL_PARENT));

		auto settingsBtn = new Button("settings_btn", "⚙"d);
		settingsBtn.styleId = "BUTTON_TRANSPARENT";
		settingsBtn.layoutWidth(32).layoutHeight(32).margins(Rect(5, 5, 2, 5));
		settingsBtn.click = delegate(Widget w) {
			_settingsPanel.visibility = (_settingsPanel.visibility == Visibility.Visible) ? Visibility.Gone
				: Visibility.Visible;
			return true;
		};
		header.addChild(settingsBtn);

		auto closeBtn = new Button("close_btn", "×"d);
		closeBtn.styleId = "BUTTON_TRANSPARENT";
		closeBtn.layoutWidth(32).layoutHeight(32).margins(Rect(2, 5, 5, 5));
		closeBtn.click = delegate(Widget w) {
			if (window)
				window.close();
			return true;
		};
		header.addChild(closeBtn);
		addChild(header);

		_settingsPanel = new ScrollWidget("settings_panel");
		_settingsPanel.layoutWidth(FILL_PARENT).layoutHeight(320)
			.backgroundColor(0xFF1A1A1A).padding(10);
		_settingsPanel.visibility = Visibility.Gone;

		auto settingsContent = new VerticalLayout();
		settingsContent.addChild(new TextWidget(null, "Settings"d)
				.textColor(0xFFFFFFFF).fontSize(18));
		settingsContent.addChild(new TextWidget(null,
				(APP_NAME ~ " v" ~ APP_VERSION).to!dstring).textColor(0xFF888888).fontSize(12));
		settingsContent.addChild(new TextWidget(null, "Latitude:"d).textColor(0xFFCCCCCC));
		_latEdit = new EditLine("lat_edit", "51.5074"d);
		settingsContent.addChild(_latEdit);
		settingsContent.addChild(new TextWidget(null, "Longitude:"d).textColor(0xFFCCCCCC));
		_lonEdit = new EditLine("lon_edit", "0.1278"d);
		settingsContent.addChild(_lonEdit);
		_showLocCheck = new CheckBox("show_loc_check", "Show Location"d);
		_showLocCheck.checked = true;
		settingsContent.addChild(_showLocCheck);

		auto applyBtn = new Button("apply_btn", "Apply"d);
		applyBtn.click = delegate(Widget w) {
			try
			{
				_widget.latitude = to!double(_latEdit.text);
				_widget.longitude = to!double(_lonEdit.text);
				_widget.showLocation = _showLocCheck.checked;
				_widget.requestLayout();
				_settingsPanel.visibility = Visibility.Gone;
			}
			catch (Exception e)
			{
			}
			return true;
		};
		settingsContent.addChild(applyBtn);

		// Standardized 3-section Updates & Diagnostics
		auto mgr = ensureEssentials();
		auto snap = mgr.snapshot();

		settingsContent.addChild(new TextWidget(null, "Version & Updates"d)
				.textColor(0xFFFFFFFF).fontSize(15).margins(Rect(0, 14, 0, 4)));
		settingsContent.addChild(new TextWidget(null,
				to!dstring("v" ~ snap.currentVersion ~ "  |  build " ~ snap.buildId ~ "  |  " ~ snap.installChannel))
				.textColor(0xFFCCCCCC).fontSize(11));
		auto updStatus = new TextWidget(null, to!dstring(snap.statusMessage));
		updStatus.textColor(0xFFAAAAAA).fontSize(10);
		settingsContent.addChild(updStatus);

		auto updRow = new HorizontalLayout();
		auto checkUpdBtn = new Button("check_updates_btn", "Check for updates"d);
		auto instUpdBtn = new Button("install_update_btn", "Install & restart"d);
		instUpdBtn.enabled = snap.canApply;
		checkUpdBtn.click = delegate(Widget) {
			auto next = mgr.checkForUpdates();
			updStatus.text = to!dstring(next.statusMessage);
			instUpdBtn.enabled = next.canApply;
			return true;
		};
		instUpdBtn.click = delegate(Widget) {
			auto next = mgr.installUpdate();
			updStatus.text = to!dstring(next.statusMessage);
			return true;
		};
		updRow.addChild(checkUpdBtn);
		updRow.addChild(instUpdBtn);
		settingsContent.addChild(updRow);

		auto autoUpdCb = new CheckBox("auto_update_check", "Check automatically on startup"d);
		autoUpdCb.checked = snap.autoCheckEnabled;
		autoUpdCb.textColor(0xFFCCCCCC);
		autoUpdCb.click = delegate(Widget w) { mgr.setAutoCheck((cast(CheckBox) w).checked); return true; };
		settingsContent.addChild(autoUpdCb);

		settingsContent.addChild(new TextWidget(null, "Debug Information"d)
				.textColor(0xFFFFFFFF).fontSize(15).margins(Rect(0, 12, 0, 4)));
		auto dbgFeedback = new TextWidget(null, ""d);
		dbgFeedback.textColor(0xFF88CCFF).fontSize(10);
		auto dbgRow = new HorizontalLayout();
		auto copyDbgBtn = new Button("copy_dbg_btn", "Copy debug info"d);
		auto expDbgBtn = new Button("exp_dbg_btn", "Export debug dump..."d);
		copyDbgBtn.click = delegate(Widget) {
			const ok = mgr.copyDebugInfo();
			dbgFeedback.text = ok ? "Copied debug info."d : "Clipboard unavailable."d;
			return true;
		};
		expDbgBtn.click = delegate(Widget) {
			auto p = mgr.exportDebugDumpFile();
			dbgFeedback.text = to!dstring("Exported: " ~ p);
			return true;
		};
		dbgRow.addChild(copyDbgBtn);
		dbgRow.addChild(expDbgBtn);
		settingsContent.addChild(dbgRow);
		settingsContent.addChild(dbgFeedback);

		settingsContent.addChild(new TextWidget(null, "Application Logs"d)
				.textColor(0xFFFFFFFF).fontSize(15).margins(Rect(0, 12, 0, 4)));
		settingsContent.addChild(new TextWidget(null, to!dstring("Log: " ~ snap.logFilePath))
				.textColor(0xFFAAAAAA).fontSize(10));
		auto logRow = new HorizontalLayout();
		auto openLogBtn = new Button("open_log_btn", "Open log file"d);
		auto openLogsDirBtn = new Button("open_logs_dir_btn", "Open logs folder"d);
		openLogBtn.click = delegate(Widget) { mgr.openLogFile(); return true; };
		openLogsDirBtn.click = delegate(Widget) { mgr.openLogsFolder(); return true; };
		logRow.addChild(openLogBtn);
		logRow.addChild(openLogsDirBtn);
		settingsContent.addChild(logRow);

		auto verbLogCb = new CheckBox("verbose_log_check", "Debug logging (verbose)"d);
		verbLogCb.checked = snap.verboseLogging;
		verbLogCb.textColor(0xFFCCCCCC);
		verbLogCb.click = delegate(Widget w) { mgr.setVerboseLogging((cast(CheckBox) w).checked); return true; };
		settingsContent.addChild(verbLogCb);

		_settingsPanel.contentWidget = settingsContent;
		addChild(_settingsPanel);

		_widget = new SunMoonWidget("sun_moon");
		_widget.layoutWidth(FILL_PARENT).layoutHeight(FILL_PARENT);
		addChild(_widget);

		setTimer(1000);
	}

	override bool onTimer(ulong id)
	{
		_widget.invalidate();
		return true;
	}

	override bool onMouseEvent(MouseEvent event)
	{
		if (event.action == MouseAction.ButtonDown && event.button == MouseButton.Left)
		{
			_dragStartX = event.x;
			_dragStartY = event.y;
			return true;
		}
		if (event.action == MouseAction.Move && (event.flags & MouseFlag.LButton))
		{
			if (window)
			{
				Rect wr = window.windowRect;
				window.moveWindow(Point(wr.left + event.x - _dragStartX, wr.top + event.y - _dragStartY));
			}
			return true;
		}
		return super.onMouseEvent(event);
	}
}

extern (C) int UIAppMain(string[] args)
{
	Window window = Platform.instance.createWindow("Nocturne"d, null,
			WindowFlag.Resizable | WindowFlag.Borderless, 440, 560);
	window.mainWidget = new MainView();
	window.show();
	return Platform.instance.enterMessageLoop();
}
