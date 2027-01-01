#!/usr/bin/python3
"""YouTube for the Switch: a native app drawn by the graphics chip, with the video decoded by the video chip."""
import ctypes, glob, json, locale, os, re, struct, subprocess, sys
from PyQt5.QtCore import (QEvent, QMetaObject, QObject, QProcess, QSize, QSocketNotifier, Qt, QTimer, QUrl, Q_ARG, Q_CLASSINFO, QVariant,
                          pyqtProperty, pyqtSignal, pyqtSlot)
from PyQt5.QtDBus import QDBusConnection, QDBusInterface
from PyQt5.QtGui import QColor, QFont, QGuiApplication, QOpenGLFramebufferObject
from PyQt5.QtNetwork import QNetworkAccessManager, QNetworkDiskCache
from PyQt5.QtQml import QQmlNetworkAccessManagerFactory, qmlRegisterType
from PyQt5.QtQuick import QQuickFramebufferObject, QQuickView

HERE = os.path.dirname(os.path.realpath(__file__))
DATA = os.path.expanduser("~/.local/share/switch-tube")
CACHE = os.path.expanduser("~/.cache/switch-tube")
NAME = "local.SwitchTube"
import mpv

gl = ctypes.CDLL("libGL.so.1")
gl.glXGetProcAddressARB.restype, gl.glXGetProcAddressARB.argtypes = ctypes.c_void_p, [ctypes.c_char_p]
find_gl = mpv.MpvGlGetProcAddressFn(lambda _, name: gl.glXGetProcAddressARB(name) or 0)


# Videos are uploaded up to 19 dB apart. This lifts the quiet ones; nothing gets above -1.5 dB, so the speaker stays clean.
LEVEL = "lavfi=[acompressor=threshold=-32dB:ratio=5:attack=15:release=400:knee=6,volume=21dB,alimiter=limit=0.84:level=false:attack=4:release=60]"


class Drawing(QQuickFramebufferObject.Renderer):
    def __init__(self, item):
        super().__init__()
        self.item, self.ctx, self.surfaces = item, None, []

    def createFramebufferObject(self, size):
        if not self.ctx:
            self.ctx = mpv.MpvRenderContext(self.item.mp, "opengl", opengl_init_params={"get_proc_address": find_gl})
            self.ctx.update_cb = self.item.frame.emit
            self.item.ctx = self.ctx
            self.item.ready.emit()
        f = QOpenGLFramebufferObject(QSize(1280, 720))
        self.surfaces.append(f)         # the drawing thread uses it, Python must not throw it away
        return f

    def render(self):
        f = self.framebufferObject()
        self.ctx.render(flip_y=False, block_for_target_time=False, opengl_fbo={"w": f.width(), "h": f.height(), "fbo": f.handle()})
        self.item.window().resetOpenGLState()


class Player(QQuickFramebufferObject):
    frame, ready, ended, failed = pyqtSignal(), pyqtSignal(), pyqtSignal(), pyqtSignal()
    timeChanged, lengthChanged, bufferChanged = pyqtSignal(), pyqtSignal(), pyqtSignal()
    pausedChanged, waitingChanged, playingChanged = pyqtSignal(), pyqtSignal(), pyqtSignal()
    got = pyqtSignal(str, "QVariant")
    opened = pyqtSignal()

    def __init__(self, parent=None):
        super().__init__(parent)
        self.ctx, self.drawing, self.job, self.sub, self.in_ = None, None, None, "", False
        self.v = {"time": 0.0, "length": 0.0, "paused": False, "waiting": False, "buffer": 0.0, "playing": False}
        self.mp = mpv.MPV(vo="libmpv", hwdec="no", vd="h264_nvv4l2,vp9_nvv4l2", profile="fast", ytdl=False, keep_open="yes", idle="yes",
                          osc=False, input_default_bindings=False, cache="yes", demuxer_max_bytes="48MiB", demuxer_max_back_bytes="16MiB",
                          video_sync="audio", audio_client_name="YouTube", af=LEVEL, sub_font_size=44, sub_auto="no", sub_font="Noto Sans", network_timeout=15)
        self.frame.connect(self.update)
        self.ready.connect(self.begin)
        self.got.connect(self.take)
        self.opened.connect(self.inside)
        for name, key, step in (("time-pos", "time", .2), ("duration", "length", .5), ("demuxer-cache-time", "buffer", 1), ("pause", "paused", 0),
                                ("paused-for-cache", "waiting", 0), ("eof-reached", "eof", 0), ("vo-configured", "playing", 0)):
            self.mp.observe_property(name, self.watcher(key, step))

        @self.mp.event_callback("end-file")
        def over(e):
            if getattr(e.data, "reason", 0) == 4:       # 4 = it could not be opened
                self.failed.emit()
        self.over = over

        @self.mp.event_callback("file-loaded")
        def loaded(_):
            self.opened.emit()
        self.loaded = loaded

    def watcher(self, key, step):
        last = [None]

        def see(_, value):
            if value is None:
                value = 0.0 if step else False
            if step and last[0] is not None and abs(value - last[0]) < step:
                return
            last[0] = value
            self.got.emit(key, value)
        return see

    def take(self, key, value):
        if key == "eof":
            if value:
                self.ended.emit()
            return
        if self.v[key] != value:
            self.v[key] = value
            getattr(self, key + "Changed").emit()

    def createRenderer(self):
        self.drawing = Drawing(self)
        return self.drawing

    time = pyqtProperty(float, lambda s: float(s.v["time"]), notify=timeChanged)
    length = pyqtProperty(float, lambda s: float(s.v["length"]), notify=lengthChanged)
    buffer = pyqtProperty(float, lambda s: float(s.v["buffer"]), notify=bufferChanged)
    paused = pyqtProperty(bool, lambda s: bool(s.v["paused"]), notify=pausedChanged)
    waiting = pyqtProperty(bool, lambda s: bool(s.v["waiting"]), notify=waitingChanged)
    playing = pyqtProperty(bool, lambda s: bool(s.v["playing"]), notify=playingChanged)

    @pyqtSlot(str, str, float)
    def load(self, video, audio, start):
        self.job, self.sub, self.in_ = (video, audio, start), "", False
        if self.ctx:
            self.begin()

    def begin(self):
        job, self.job = self.job, None
        if not job:
            return
        video, audio, start = job
        long = lambda s: f"%{len(s.encode())}%{s}"
        extra = [f"start={start:.1f}"] + ([f"audio-file={long(audio)}"] if audio else [])
        self.mp.pause = False
        self.mp.command("loadfile", video, "replace", ",".join(extra))

    @pyqtSlot()
    def stop(self):
        self.job = None
        self.mp.command("stop")

    @pyqtSlot(bool)
    def pause(self, on):
        self.mp.pause = on

    @pyqtSlot(float)
    def seek(self, t):
        if self.v["playing"]:
            self.v["time"] = t
            self.timeChanged.emit()
            self.mp.command_async("seek", t, "absolute")

    @pyqtSlot(float)
    def rate(self, r):
        self.mp.speed = r

    @pyqtSlot(str)
    def caption(self, path):
        """Shows the subtitles in this file; an empty path takes them away."""
        self.sub = path
        self.put_sub()

    def inside(self):
        self.in_ = True
        self.put_sub()

    def put_sub(self):
        if not self.in_:
            return                      # comes as soon as the video is open
        for t in self.mp.track_list or []:
            if t.get("type") == "sub" and t.get("external"):
                self.mp.command("sub-remove", t["id"])
        if self.sub:
            with open(self.sub, encoding="utf-8") as f:
                self.mp.sub_scale = 1.3 if "\u202b" in f.read(400) else 1.0        # Arabic letters are drawn smaller than Latin ones
            self.mp.command("sub-add", self.sub, "select")
            self.mp.sub_visibility = True

    @pyqtSlot(result=str)
    def report(self):
        g = lambda k: self.mp._get_property(k)
        return f"{g('video-codec')} | fps {g('estimated-vf-fps')} | dropped {g('frame-drop-count')} decoder {g('decoder-frame-drop-count')} delayed {g('vo-delayed-frame-count')}"


class Link(QObject):
    """Requests to the fetcher, and what this person watched and follows. All of it stays on the Switch."""
    reply = pyqtSignal(int, "QVariant")
    film = pyqtSignal(bool)

    def __init__(self):
        super().__init__()
        os.makedirs(DATA, exist_ok=True)
        try:
            self.kept = json.load(open(DATA + "/state.json"))
        except (OSError, ValueError):
            self.kept = {}
        self.page = None
        self.proc = QProcess(self)
        self.proc.setProcessChannelMode(QProcess.ForwardedErrorChannel)
        self.proc.readyReadStandardOutput.connect(self.read)
        self.proc.finished.connect(lambda: QTimer.singleShot(500, self.start))
        self.saver = QTimer(self)
        self.saver.setSingleShot(True)
        self.saver.timeout.connect(self.write)
        self.start()

    def start(self):
        self.proc.start("/usr/bin/python3", ["-I", HERE + "/fetch.py"])

    def read(self):
        while self.proc.canReadLine():
            try:
                d = json.loads(bytes(self.proc.readLine()))
            except ValueError:
                continue
            self.reply.emit(d["n"], d["a"])

    @pyqtSlot(int, str, str)
    def ask(self, n, op, args):
        self.proc.write((json.dumps({"n": n, "op": op, "args": json.loads(args)}) + "\n").encode())

    @pyqtSlot(result=str)
    def state(self):
        return json.dumps(self.kept)

    @pyqtSlot(str)
    def keep(self, s):
        self.kept = json.loads(s)
        self.saver.start(1500)

    def write(self):
        with open(DATA + "/state.new", "w") as f:
            json.dump(self.kept, f)
        os.replace(DATA + "/state.new", DATA + "/state.json")

    @pyqtSlot(bool)
    def watching(self, on):
        self.film.emit(on)

    @pyqtSlot()
    def login(self):
        """Google's own sign-in page, in a small browser of its own. What is typed there is not seen here."""
        if self.page and self.page.state() != QProcess.NotRunning:
            return
        self.page = QProcess(self)
        self.page.start("/opt/chromium.org/chromium/chrome", [        # directly: the usual starter switches the safety sandbox off
            "--user-data-dir=" + os.path.expanduser("~/.config/switch-tube-login"), "--password-store=basic", "--no-first-run", "--no-default-browser-check",
            "--disable-sync", "--app=https://accounts.google.com/ServiceLogin?service=youtube&continue=https%3A%2F%2Fwww.youtube.com%2F"])
        QTimer.singleShot(5000, lambda: QProcess.startDetached("/usr/local/bin/switch-osk", ["show"]))

    @pyqtSlot(result=bool)
    def asking(self):
        return bool(self.page and self.page.state() != QProcess.NotRunning)

    @pyqtSlot()
    def logged(self):
        if self.asking():
            self.page.terminate()
        QProcess.startDetached("/usr/local/bin/switch-osk", ["hide"])

    @pyqtSlot()
    def home(self):
        QProcess.startDetached("/usr/local/bin/switch-home", [])


class Net(QQmlNetworkAccessManagerFactory):
    alive = []              # Python must not throw these away while the picture thread uses them

    def create(self, parent):
        m = QNetworkAccessManager(parent)
        c = QNetworkDiskCache(m)
        c.setCacheDirectory(CACHE)
        c.setMaximumCacheSize(80 << 20)
        m.setCache(c)
        self.alive += [m, c]
        return m


class Hands(QObject):
    """The blue frame shows only while the buttons are used, not while fingers are."""
    def __init__(self, view):
        super().__init__()
        self.view = view

    def eventFilter(self, _, e):
        if e.type() in (QEvent.KeyPress, QEvent.MouseButtonPress, QEvent.TouchBegin) and self.view.rootObject():
            self.view.rootObject().setProperty("buttons", e.type() == QEvent.KeyPress)
        return False


PAD = "Nintendo Switch Lite Gamepad"


class Triggers(QObject):
    """ZR skips forward, ZL skips back, also while held. Elsewhere they stay the mouse buttons they are."""
    KEYS = {0x138: -10, 0x139: 10}

    def __init__(self, view, link):
        super().__init__()
        self.view, self.fd, self.listen, self.by, self.old, self.film = view, None, None, 0, None, False
        link.film.connect(self.opened)
        self.again = QTimer(self)
        self.again.timeout.connect(self.skip)
        QGuiApplication.instance().applicationStateChanged.connect(self.front)
        self.open()

    def open(self):
        for d in glob.glob("/sys/class/input/event*/device/name"):
            try:
                if open(d).read().strip() == PAD:
                    self.fd = os.open("/dev/input/" + d.split("/")[4], os.O_RDONLY | os.O_NONBLOCK)
                    self.listen = QSocketNotifier(self.fd, QSocketNotifier.Read, self)
                    self.listen.activated.connect(self.read)
                    return
            except OSError:
                pass

    def read(self, *_):
        try:
            data = os.read(self.fd, 24 * 64)
        except BlockingIOError:
            return
        except OSError:                 # gone after sleep: look for it again
            self.listen.setEnabled(False)
            os.close(self.fd)
            QTimer.singleShot(2000, self.open)
            return
        for i in range(0, len(data) - 23, 24):
            kind, code, value = struct.unpack_from("HHi", data, i + 16)
            if kind == 1 and code in self.KEYS:
                self.again.stop()
                if value == 1 and self.view.isActive():
                    self.by = self.KEYS[code]
                    self.skip()
                    self.again.start(450)

    def skip(self):
        root = self.view.rootObject()
        if root and self.view.isActive():
            QMetaObject.invokeMethod(root, "trigger", Q_ARG(QVariant, self.by))
        else:
            self.again.stop()

    def opened(self, on):
        self.film = on
        self.front(QGuiApplication.applicationState())

    def front(self, state):
        """While a video is open in front, the two buttons are not mouse buttons as well."""
        if not self.film:
            state = Qt.ApplicationInactive
        try:
            if state == Qt.ApplicationActive and not self.old:
                out = subprocess.run(["xinput", "list-props", PAD], capture_output=True, text=True, timeout=3).stdout
                jobs = re.search(r"Button Mapping \(\d+\):\s*(.+)", out)[1].replace(" ", "").split(",")
                if jobs[7] != "0":
                    self.old = list(jobs)
                jobs[7] = jobs[8] = "0"
                subprocess.run(["xinput", "set-prop", PAD, "Button Mapping", *jobs], timeout=3)
            elif state != Qt.ApplicationActive and self.old:
                jobs, self.old = self.old, None
                subprocess.run(["xinput", "set-prop", PAD, "Button Mapping", *jobs], timeout=3)
        except (OSError, TypeError, IndexError, subprocess.SubprocessError):
            pass


class Remote(QObject):
    Q_CLASSINFO("D-Bus Interface", NAME)

    def __init__(self, view):
        super().__init__()
        self.view = view

    @pyqtSlot()
    def show(self):
        self.view.showFullScreen()
        self.view.raise_()
        self.view.requestActivate()

    @pyqtSlot()
    def quit(self):
        QGuiApplication.quit()

    @pyqtSlot(str, result=str)
    def run(self, js):
        """For repairs: runs a line of the app's own script and returns the answer."""
        from PyQt5.QtCore import QMetaObject, Q_ARG, Q_RETURN_ARG, QVariant
        return str(QMetaObject.invokeMethod(self.view.rootObject(), "debug", Q_RETURN_ARG(QVariant), Q_ARG(QVariant, js)))


def main():
    os.environ.setdefault("QT_QPA_PLATFORMTHEME", "")
    app = QGuiApplication(["switch-tube"] + sys.argv[1:])
    bus = QDBusConnection.sessionBus()
    locale.setlocale(locale.LC_NUMERIC, "C")
    app.setApplicationName("switch-tube")
    app.setFont(QFont("Noto Sans"))
    if not bus.registerService(NAME):
        QDBusInterface(NAME, "/", NAME).call("show")
        return 0
    qmlRegisterType(Player, "Tube", 1, 0, "Player")
    view, link, net = QQuickView(), Link(), Net()
    view.engine().setNetworkAccessManagerFactory(net)
    view.rootContext().setContextProperty("link", link)
    view.setResizeMode(QQuickView.SizeRootObjectToView)
    view.setTitle("YouTube")
    view.setColor(QColor("#0f0f0f"))
    view.setSource(QUrl.fromLocalFile(HERE + "/main.qml"))
    if view.status() == QQuickView.Error:
        return 1
    remote, hands, triggers = Remote(view), Hands(view), Triggers(view, link)
    view.installEventFilter(hands)
    bus.registerObject("/", remote, QDBusConnection.ExportAllSlots)
    view.engine().quit.connect(app.quit)
    view.resize(1280, 720)
    view.showFullScreen()
    code = app.exec_()
    triggers.opened(False)
    link.write()
    link.proc.finished.disconnect()
    link.proc.kill()
    sys.stdout.flush()
    os._exit(code)          # the video threads need no long goodbye


if __name__ == "__main__":
    sys.exit(main())
