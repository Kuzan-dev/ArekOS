// ArekOS (Vitrum KDE) — Cliente nativo Qt6 de Duplicación del teléfono (scrcpy-server 5.x).
// Ventana única Wayland nativa con video H.264, audio PCM->PipeWire, control táctil/teclado
// y barra inferior integrada (Atrás, Inicio, Multitarea, Apagar/Encender pantalla física).
#include <QApplication>
#include <QClipboard>
#include <QCloseEvent>
#include <QFrame>
#include <QHBoxLayout>
#include <QIcon>
#include <QImage>
#include <QKeyEvent>
#include <QLabel>
#include <QMouseEvent>
#include <QPainter>
#include <QPainterPath>
#include <QProcess>
#include <QRandomGenerator>
#include <QTcpSocket>
#include <QTimer>
#include <QToolButton>
#include <QVBoxLayout>
#include <QWheelEvent>
#include <QWidget>
#include <QWindow>
#include <QtEndian>
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstring>

extern "C" {
#include <libavcodec/avcodec.h>
#include <libavutil/imgutils.h>
#include <libswscale/swscale.h>
}

namespace {

constexpr uint8_t MSG_INJECT_KEYCODE = 0;
constexpr uint8_t MSG_INJECT_TEXT = 1;
constexpr uint8_t MSG_INJECT_TOUCH = 2;
constexpr uint8_t MSG_INJECT_SCROLL = 3;
constexpr uint8_t MSG_SET_CLIPBOARD = 9;
constexpr uint8_t MSG_SET_DISPLAY_POWER = 10;

constexpr uint8_t ACTION_DOWN = 0;
constexpr uint8_t ACTION_UP = 1;
constexpr uint8_t ACTION_MOVE = 2;

constexpr uint32_t KEYCODE_HOME = 3;
constexpr uint32_t KEYCODE_BACK = 4;
constexpr uint32_t KEYCODE_DPAD_UP = 19;
constexpr uint32_t KEYCODE_DPAD_DOWN = 20;
constexpr uint32_t KEYCODE_DPAD_LEFT = 21;
constexpr uint32_t KEYCODE_DPAD_RIGHT = 22;
constexpr uint32_t KEYCODE_TAB = 61;
constexpr uint32_t KEYCODE_ENTER = 66;
constexpr uint32_t KEYCODE_DEL = 67;
constexpr uint32_t KEYCODE_FORWARD_DEL = 112;
constexpr uint32_t KEYCODE_APP_SWITCH = 187;

void appendU16(QByteArray &b, uint16_t v) {
    uint16_t be = qToBigEndian(v);
    b.append(reinterpret_cast<const char *>(&be), 2);
}
void appendU32(QByteArray &b, uint32_t v) {
    uint32_t be = qToBigEndian(v);
    b.append(reinterpret_cast<const char *>(&be), 4);
}
void appendI32(QByteArray &b, int32_t v) {
    int32_t be = qToBigEndian(v);
    b.append(reinterpret_cast<const char *>(&be), 4);
}
void appendU64(QByteArray &b, uint64_t v) {
    uint64_t be = qToBigEndian(v);
    b.append(reinterpret_cast<const char *>(&be), 8);
}

class PhoneCanvas : public QWidget {
    Q_OBJECT
public:
    explicit PhoneCanvas(QWidget *parent = nullptr) : QWidget(parent) {
        setAttribute(Qt::WA_OpaquePaintEvent);
        setMouseTracking(true);
        setFocusPolicy(Qt::StrongFocus);
        setMinimumSize(220, 420);
    }

    void setFrame(const QImage &img) {
        frame_ = img;
        if (img.width() > 0 && img.height() > 0) {
            videoW_ = img.width();
            videoH_ = img.height();
        }
        update();
    }

    void setStatus(const QString &s) {
        status_ = s;
        update();
    }

    int videoWidth() const { return videoW_; }
    int videoHeight() const { return videoH_; }

Q_SIGNALS:
    void touchEvent(uint8_t action, int x, int y, int w, int h);
    void scrollEvent(int x, int y, int w, int h, float hx, float hy);
    void keycodeEvent(uint32_t keycode);
    void textEvent(const QString &text);
    void pasteEvent(const QString &text);
    void toggleScreenPowerRequested();

protected:
    void paintEvent(QPaintEvent *) override {
        QPainter p(this);
        p.fillRect(rect(), QColor(0x11, 0x11, 0x13));
        if (frame_.isNull()) {
            p.setPen(QColor(255, 255, 255, 165));
            p.drawText(rect(), Qt::AlignCenter, status_.isEmpty() ? QStringLiteral("Conectando…") : status_);
            return;
        }
        targetRect_ = computeTargetRect();
        p.setRenderHint(QPainter::SmoothPixmapTransform, true);
        p.drawImage(targetRect_, frame_);
    }

    void mousePressEvent(QMouseEvent *e) override {
        setFocus();
        if (e->button() == Qt::RightButton) {
            Q_EMIT keycodeEvent(KEYCODE_BACK);
            return;
        }
        if (e->button() == Qt::MiddleButton) {
            Q_EMIT keycodeEvent(KEYCODE_HOME);
            return;
        }
        if (e->button() == Qt::LeftButton) {
            QPoint pt;
            if (mapToPhone(e->position(), pt)) {
                dragging_ = true;
                Q_EMIT touchEvent(ACTION_DOWN, pt.x(), pt.y(), videoW_, videoH_);
            }
        }
    }

    void mouseMoveEvent(QMouseEvent *e) override {
        if (!dragging_) return;
        QPoint pt;
        if (mapToPhone(e->position(), pt)) {
            Q_EMIT touchEvent(ACTION_MOVE, pt.x(), pt.y(), videoW_, videoH_);
        }
    }

    void mouseReleaseEvent(QMouseEvent *e) override {
        if (e->button() == Qt::LeftButton && dragging_) {
            dragging_ = false;
            QPoint pt;
            mapToPhone(e->position(), pt, true);
            Q_EMIT touchEvent(ACTION_UP, pt.x(), pt.y(), videoW_, videoH_);
        }
    }

    void wheelEvent(QWheelEvent *e) override {
        QPoint pt;
        if (!mapToPhone(e->position(), pt)) return;
        float vx = static_cast<float>(e->angleDelta().x()) / 120.0f;
        float vy = static_cast<float>(e->angleDelta().y()) / 120.0f;
        Q_EMIT scrollEvent(pt.x(), pt.y(), videoW_, videoH_, vx, vy);
    }

    void keyPressEvent(QKeyEvent *e) override {
        if (e->modifiers() & Qt::AltModifier) {
            if (e->key() == Qt::Key_H) { Q_EMIT keycodeEvent(KEYCODE_HOME); return; }
            if (e->key() == Qt::Key_B) { Q_EMIT keycodeEvent(KEYCODE_BACK); return; }
            if (e->key() == Qt::Key_S) { Q_EMIT keycodeEvent(KEYCODE_APP_SWITCH); return; }
            if (e->key() == Qt::Key_O) { Q_EMIT toggleScreenPowerRequested(); return; }
        }
        if ((e->modifiers() & Qt::ControlModifier) && e->key() == Qt::Key_V) {
            const QString clip = QApplication::clipboard()->text();
            if (!clip.isEmpty()) Q_EMIT pasteEvent(clip);
            return;
        }
        switch (e->key()) {
        case Qt::Key_Return:
        case Qt::Key_Enter:     Q_EMIT keycodeEvent(KEYCODE_ENTER); return;
        case Qt::Key_Backspace: Q_EMIT keycodeEvent(KEYCODE_DEL); return;
        case Qt::Key_Delete:    Q_EMIT keycodeEvent(KEYCODE_FORWARD_DEL); return;
        case Qt::Key_Escape:    Q_EMIT keycodeEvent(KEYCODE_BACK); return;
        case Qt::Key_Tab:       Q_EMIT keycodeEvent(KEYCODE_TAB); return;
        case Qt::Key_Up:        Q_EMIT keycodeEvent(KEYCODE_DPAD_UP); return;
        case Qt::Key_Down:      Q_EMIT keycodeEvent(KEYCODE_DPAD_DOWN); return;
        case Qt::Key_Left:      Q_EMIT keycodeEvent(KEYCODE_DPAD_LEFT); return;
        case Qt::Key_Right:     Q_EMIT keycodeEvent(KEYCODE_DPAD_RIGHT); return;
        default: break;
        }
        const QString t = e->text();
        if (!t.isEmpty() && !(e->modifiers() & (Qt::ControlModifier | Qt::AltModifier | Qt::MetaModifier))) {
            Q_EMIT textEvent(t);
        }
    }

private:
    QRect computeTargetRect() const {
        if (videoW_ <= 0 || videoH_ <= 0) return rect();
        const double aspect = static_cast<double>(videoW_) / static_cast<double>(videoH_);
        int w = width();
        int h = static_cast<int>(std::round(w / aspect));
        if (h > height()) {
            h = height();
            w = static_cast<int>(std::round(h * aspect));
        }
        return QRect((width() - w) / 2, (height() - h) / 2, w, h);
    }

    bool mapToPhone(const QPointF &pos, QPoint &out, bool clamp = false) const {
        if (videoW_ <= 0 || videoH_ <= 0 || targetRect_.width() <= 0 || targetRect_.height() <= 0) return false;
        double nx = (pos.x() - targetRect_.x()) / targetRect_.width();
        double ny = (pos.y() - targetRect_.y()) / targetRect_.height();
        if (!clamp && (nx < 0.0 || nx > 1.0 || ny < 0.0 || ny > 1.0)) return false;
        nx = std::clamp(nx, 0.0, 1.0);
        ny = std::clamp(ny, 0.0, 1.0);
        out = QPoint(static_cast<int>(nx * (videoW_ - 1)), static_cast<int>(ny * (videoH_ - 1)));
        return true;
    }

    QImage frame_;
    QRect targetRect_;
    QString status_;
    int videoW_ = 0;
    int videoH_ = 0;
    bool dragging_ = false;
};

class TrafficLightsWidget : public QWidget {
    Q_OBJECT
public:
    explicit TrafficLightsWidget(QWidget *parent = nullptr) : QWidget(parent) {
        setFixedSize(56, 16);
        setMouseTracking(true);
        setCursor(Qt::ArrowCursor);
    }

Q_SIGNALS:
    void closeClicked();
    void minimizeClicked();
    void zoomClicked();

protected:
    void enterEvent(QEnterEvent *) override { hovered_ = true; update(); }
    void leaveEvent(QEvent *) override { hovered_ = false; pressed_ = -1; update(); }
    void mousePressEvent(QMouseEvent *e) override {
        if (e->button() == Qt::LeftButton) {
            pressed_ = hitIndex(e->position().x());
            update();
        }
    }
    void mouseReleaseEvent(QMouseEvent *e) override {
        if (e->button() == Qt::LeftButton && pressed_ >= 0) {
            int hit = hitIndex(e->position().x());
            int act = (hit == pressed_) ? pressed_ : -1;
            pressed_ = -1;
            update();
            if (act == 0) Q_EMIT closeClicked();
            else if (act == 1) Q_EMIT minimizeClicked();
            else if (act == 2) Q_EMIT zoomClicked();
        }
    }
    void paintEvent(QPaintEvent *) override {
        QPainter p(this);
        p.setRenderHint(QPainter::Antialiasing, true);
        static const QColor fills[3] = { QColor("#FF5F57"), QColor("#FEBC2E"), QColor("#28C840") };
        static const QColor rims[3]  = { QColor("#E0443E"), QColor("#DEA123"), QColor("#1AAB29") };
        static const QColor glyphs[3] = { QColor("#4D0000"), QColor("#995700"), QColor("#006500") };
        const bool active = window()->isActiveWindow() || hovered_;

        for (int i = 0; i < 3; ++i) {
            const qreal cx = 6.0 + i * 20.0;
            const qreal cy = 8.0;
            QColor rim = active ? rims[i] : QColor("#3C3C3E");
            QColor fill = active ? fills[i] : QColor("#4E4E50");
            if (pressed_ == i) { rim = rim.darker(118); fill = fill.darker(118); }

            p.setPen(Qt::NoPen);
            p.setBrush(rim);
            p.drawEllipse(QPointF(cx, cy), 6.0, 6.0);
            p.setBrush(fill);
            p.drawEllipse(QPointF(cx, cy), 5.0, 5.0);

            if (hovered_) {
                p.save();
                p.setOpacity(0.85);
                if (i == 0) {
                    p.setPen(QPen(glyphs[0], 1.25, Qt::SolidLine, Qt::RoundCap));
                    p.drawLine(QPointF(cx - 2.3, cy - 2.3), QPointF(cx + 2.3, cy + 2.3));
                    p.drawLine(QPointF(cx + 2.3, cy - 2.3), QPointF(cx - 2.3, cy + 2.3));
                } else if (i == 1) {
                    p.setBrush(glyphs[1]);
                    p.drawRect(QRectF(cx - 3.4, cy - 0.6, 6.8, 1.2));
                } else {
                    p.setBrush(glyphs[2]);
                    QPolygonF t1;
                    t1 << QPointF(cx - 2.8, cy - 2.8) << QPointF(cx + 1.8, cy - 2.8) << QPointF(cx - 2.8, cy + 1.8);
                    QPolygonF t2;
                    t2 << QPointF(cx + 2.8, cy + 2.8) << QPointF(cx - 1.8, cy + 2.8) << QPointF(cx + 2.8, cy - 1.8);
                    p.drawPolygon(t1);
                    p.drawPolygon(t2);
                }
                p.restore();
            }
        }
    }

private:
    int hitIndex(qreal x) const {
        for (int i = 0; i < 3; ++i) {
            if (std::abs(x - (6.0 + i * 20.0)) <= 7.0) return i;
        }
        return -1;
    }
    bool hovered_ = false;
    int pressed_ = -1;
};

class VitrumTitleBar : public QFrame {
    Q_OBJECT
public:
    explicit VitrumTitleBar(const QString &title, QWidget *parent = nullptr) : QFrame(parent) {
        setObjectName(QStringLiteral("titlebar"));
        setFixedHeight(28);
        auto *hl = new QHBoxLayout(this);
        hl->setContentsMargins(10, 0, 10, 0);
        hl->setSpacing(0);

        lights_ = new TrafficLightsWidget(this);
        titleLbl_ = new QLabel(title, this);
        titleLbl_->setObjectName(QStringLiteral("titlelbl"));
        titleLbl_->setAlignment(Qt::AlignCenter);

        auto *spacer = new QWidget(this);
        spacer->setFixedWidth(56);

        hl->addWidget(lights_, 0, Qt::AlignVCenter);
        hl->addWidget(titleLbl_, 1, Qt::AlignVCenter);
        hl->addWidget(spacer, 0);

        connect(lights_, &TrafficLightsWidget::closeClicked, this, [this] { window()->close(); });
        connect(lights_, &TrafficLightsWidget::minimizeClicked, this, [this] { window()->showMinimized(); });
        connect(lights_, &TrafficLightsWidget::zoomClicked, this, [this] {
            window()->isMaximized() ? window()->showNormal() : window()->showMaximized();
        });
    }

    void setTitleText(const QString &t) { titleLbl_->setText(t); }
    void refreshLights() { lights_->update(); }

protected:
    void mousePressEvent(QMouseEvent *e) override {
        if (e->button() == Qt::LeftButton && window()->windowHandle()) {
            window()->windowHandle()->startSystemMove();
        }
    }
    void mouseDoubleClickEvent(QMouseEvent *e) override {
        if (e->button() == Qt::LeftButton) {
            window()->isMaximized() ? window()->showNormal() : window()->showMaximized();
        }
    }

private:
    TrafficLightsWidget *lights_ = nullptr;
    QLabel *titleLbl_ = nullptr;
};

class PhoneWindow : public QWidget {
    Q_OBJECT
public:
    PhoneWindow(QString adb, QString serverJar, QString serial, QString title,
                bool enableAudio, bool wantScreenOff, bool startLocked, int maxSize, int maxFps, bool stayAwake,
                QString testGrab = {})
        : adb_(std::move(adb)), serverJar_(std::move(serverJar)), serial_(std::move(serial)),
          enableAudio_(enableAudio), wantScreenOff_(wantScreenOff), startLocked_(startLocked),
          maxSize_(maxSize), maxFps_(maxFps), stayAwake_(stayAwake), testGrab_(std::move(testGrab)) {
        setWindowFlags(Qt::Window | Qt::FramelessWindowHint);
        setAttribute(Qt::WA_TranslucentBackground);
        setMouseTracking(true);
        setWindowTitle(title);
        setWindowIcon(QIcon::fromTheme(QStringLiteral("vitrum-telefono"), QIcon::fromTheme(QStringLiteral("smartphone-symbolic"))));
        resize(380, 888);
        setStyleSheet(QStringLiteral(
            "QFrame#titlebar { background: #1c1c1e; border-bottom: 1px solid rgba(255,255,255,0.08); border-top-left-radius: 10px; border-top-right-radius: 10px; }"
            "QLabel#titlelbl { color: rgba(255,255,255,0.82); font-size: 12px; font-weight: 600; background: transparent; }"
            "QFrame#navbar { background: #1c1c1e; border-top: 1px solid rgba(255,255,255,0.09); border-bottom-left-radius: 10px; border-bottom-right-radius: 10px; }"
            "QToolButton { background: transparent; border: none; border-radius: 7px; padding: 5px 10px; color: rgba(255,255,255,0.88); }"
            "QToolButton:hover { background: rgba(255,255,255,0.12); }"
            "QToolButton:pressed { background: rgba(10,132,255,0.38); }"
            "QToolButton:checked { background: rgba(10,132,255,0.28); }"
            "QFrame#sep { background: rgba(255,255,255,0.14); max-width: 1px; margin: 6px 2px; }"
        ));
        setObjectName(QStringLiteral("root"));

        auto *vbox = new QVBoxLayout(this);
        vbox->setContentsMargins(1, 1, 1, 1);
        vbox->setSpacing(0);

        titleBar_ = new VitrumTitleBar(title, this);
        vbox->addWidget(titleBar_, 0);

        canvas_ = new PhoneCanvas(this);
        vbox->addWidget(canvas_, 1);

        auto *navbar = new QFrame(this);
        navbar->setObjectName(QStringLiteral("navbar"));
        navbar->setFixedHeight(38);
        auto *hbox = new QHBoxLayout(navbar);
        hbox->setContentsMargins(10, 4, 10, 4);
        hbox->setSpacing(6);
        hbox->addStretch();

        auto makeBtn = [&](const QString &icon, const QString &tip, bool checkable = false) {
            auto *b = new QToolButton(navbar);
            b->setIcon(QIcon::fromTheme(icon));
            b->setIconSize(QSize(16, 16));
            b->setToolTip(tip);
            b->setFocusPolicy(Qt::NoFocus);
            b->setCheckable(checkable);
            b->setCursor(Qt::PointingHandCursor);
            return b;
        };

        auto *btnBack = makeBtn(QStringLiteral("go-previous-symbolic"), QStringLiteral("Atrás"));
        auto *btnHome = makeBtn(QStringLiteral("go-home-symbolic"), QStringLiteral("Inicio"));
        auto *btnRec = makeBtn(QStringLiteral("view-grid-symbolic"), QStringLiteral("Multitarea"));
        auto *sep = new QFrame(navbar);
        sep->setObjectName(QStringLiteral("sep"));
        sep->setFixedWidth(1);
        btnPower_ = makeBtn(QStringLiteral("preferences-desktop-display-randr-symbolic"),
                            QStringLiteral("Apagar / encender pantalla del teléfono"), true);

        hbox->addWidget(btnBack);
        hbox->addWidget(btnHome);
        hbox->addWidget(btnRec);
        hbox->addWidget(sep);
        hbox->addWidget(btnPower_);
        hbox->addStretch();
        vbox->addWidget(navbar, 0);

        titleBar_->installEventFilter(this);
        canvas_->installEventFilter(this);
        navbar->installEventFilter(this);
        titleBar_->setMouseTracking(true);
        navbar->setMouseTracking(true);

        connect(btnBack, &QToolButton::clicked, this, [this] { sendKeycode(KEYCODE_BACK); });
        connect(btnHome, &QToolButton::clicked, this, [this] { sendKeycode(KEYCODE_HOME); });
        connect(btnRec, &QToolButton::clicked, this, [this] { sendKeycode(KEYCODE_APP_SWITCH); });
        connect(btnPower_, &QToolButton::clicked, this, [this] { togglePhysicalScreen(); });

        connect(canvas_, &PhoneCanvas::touchEvent, this, &PhoneWindow::sendTouch);
        connect(canvas_, &PhoneCanvas::scrollEvent, this, &PhoneWindow::sendScroll);
        connect(canvas_, &PhoneCanvas::keycodeEvent, this, &PhoneWindow::sendKeycode);
        connect(canvas_, &PhoneCanvas::textEvent, this, &PhoneWindow::sendText);
        connect(canvas_, &PhoneCanvas::pasteEvent, this, &PhoneWindow::sendPaste);
        connect(canvas_, &PhoneCanvas::toggleScreenPowerRequested, this, &PhoneWindow::togglePhysicalScreen);

        QTimer::singleShot(50, this, &PhoneWindow::startSession);
    }

    ~PhoneWindow() override { cleanup(); }

protected:
    void paintEvent(QPaintEvent *) override {
        QPainter p(this);
        p.setRenderHint(QPainter::Antialiasing, true);
        const qreal r = isMaximized() ? 0.0 : 10.0;
        const QRectF rf = QRectF(rect()).adjusted(0.5, 0.5, -0.5, -0.5);
        QPainterPath path;
        path.addRoundedRect(rf, r, r);
        p.fillPath(path, QColor(0x11, 0x11, 0x13));
        p.setPen(QPen(QColor(255, 255, 255, 36), 1.0));
        p.drawPath(path);
    }

    void changeEvent(QEvent *e) override {
        if (e->type() == QEvent::ActivationChange && titleBar_) titleBar_->refreshLights();
        if (e->type() == QEvent::WindowStateChange) update();
        QWidget::changeEvent(e);
    }

    Qt::Edges resizeEdgesAt(const QPointF &p) const {
        if (isMaximized()) return {};
        constexpr qreal edgeM = 7.0;
        constexpr qreal cornerM = 14.0;
        Qt::Edges edges;
        const bool nearL = p.x() <= edgeM;
        const bool nearR = p.x() >= width() - edgeM;
        const bool nearT = p.y() <= edgeM;
        const bool nearB = p.y() >= height() - edgeM;
        if (nearL) edges |= Qt::LeftEdge;
        else if (nearR) edges |= Qt::RightEdge;
        if (nearT) edges |= Qt::TopEdge;
        else if (nearB) edges |= Qt::BottomEdge;
        // Ampliar zona de agarre en las 4 esquinas para que sea fácil redimensionar
        if (edges) {
            if (p.x() <= cornerM) edges |= Qt::LeftEdge;
            else if (p.x() >= width() - cornerM) edges |= Qt::RightEdge;
            if (p.y() <= cornerM) edges |= Qt::TopEdge;
            else if (p.y() >= height() - cornerM) edges |= Qt::BottomEdge;
        }
        return edges;
    }

    void applyResizeCursor(Qt::Edges edges) {
        if ((edges == (Qt::LeftEdge | Qt::TopEdge)) || (edges == (Qt::RightEdge | Qt::BottomEdge)))
            setCursor(Qt::SizeFDiagCursor);
        else if ((edges == (Qt::RightEdge | Qt::TopEdge)) || (edges == (Qt::LeftEdge | Qt::BottomEdge)))
            setCursor(Qt::SizeBDiagCursor);
        else if (edges & (Qt::LeftEdge | Qt::RightEdge))
            setCursor(Qt::SizeHorCursor);
        else if (edges & (Qt::TopEdge | Qt::BottomEdge))
            setCursor(Qt::SizeVerCursor);
        else
            unsetCursor();
    }

    bool eventFilter(QObject *obj, QEvent *ev) override {
        if (ev->type() == QEvent::MouseMove) {
            auto *me = static_cast<QMouseEvent *>(ev);
            const QPointF local = mapFromGlobal(me->globalPosition());
            const Qt::Edges edges = resizeEdgesAt(local);
            applyResizeCursor(edges);
            if (edges) return true;
        } else if (ev->type() == QEvent::MouseButtonPress) {
            auto *me = static_cast<QMouseEvent *>(ev);
            if (me->button() == Qt::LeftButton && windowHandle()) {
                const QPointF local = mapFromGlobal(me->globalPosition());
                const Qt::Edges edges = resizeEdgesAt(local);
                if (edges) {
                    windowHandle()->startSystemResize(edges);
                    return true;
                }
            }
        }
        return QWidget::eventFilter(obj, ev);
    }

    void mousePressEvent(QMouseEvent *e) override {
        if (e->button() == Qt::LeftButton && windowHandle()) {
            const Qt::Edges edges = resizeEdgesAt(e->position());
            if (edges) {
                windowHandle()->startSystemResize(edges);
                return;
            }
        }
        QWidget::mousePressEvent(e);
    }

    void mouseMoveEvent(QMouseEvent *e) override {
        applyResizeCursor(resizeEdgesAt(e->position()));
        QWidget::mouseMoveEvent(e);
    }

    void closeEvent(QCloseEvent *e) override {
        cleanup();
        QWidget::closeEvent(e);
    }

private:
    void startSession() {
        canvas_->setStatus(QStringLiteral("Conectando con el teléfono…"));
        scid_ = QString::number(QRandomGenerator::global()->bounded(0x10000000, 0x7fffffff), 16);
        port_ = QRandomGenerator::global()->bounded(27200, 27900);

        QProcess::execute(adb_, {QStringLiteral("-s"), serial_, QStringLiteral("push"),
                                 serverJar_, QStringLiteral("/data/local/tmp/scrcpy-server.jar")});
        QProcess::execute(adb_, {QStringLiteral("-s"), serial_, QStringLiteral("forward"),
                                 QStringLiteral("tcp:%1").arg(port_),
                                 QStringLiteral("localabstract:scrcpy_%1").arg(scid_)});

        QString cmd = QStringLiteral(
            "CLASSPATH=/data/local/tmp/scrcpy-server.jar app_process / com.genymobile.scrcpy.Server 5.0.1 "
            "scid=%1 tunnel_forward=true cleanup=false video_codec=h264 audio=%2 control=true "
            "send_device_meta=true send_frame_meta=true max_fps=%3 stay_awake=%4")
            .arg(scid_, enableAudio_ ? QStringLiteral("true") : QStringLiteral("false"))
            .arg(maxFps_ > 0 ? maxFps_ : 60)
            .arg(stayAwake_ ? QStringLiteral("true") : QStringLiteral("false"));
        if (enableAudio_) cmd += QStringLiteral(" audio_codec=raw");
        if (maxSize_ > 0) cmd += QStringLiteral(" max_size=%1").arg(maxSize_);

        serverProc_ = new QProcess(this);
        serverProc_->start(adb_, {QStringLiteral("-s"), serial_, QStringLiteral("shell"), cmd});

        // Inicializar decodificador H.264 en memoria (libavcodec, latencia cero)
        const AVCodec *codec = avcodec_find_decoder(AV_CODEC_ID_H264);
        if (codec) {
            codecCtx_ = avcodec_alloc_context3(codec);
            codecCtx_->flags |= AV_CODEC_FLAG_LOW_DELAY;
            codecCtx_->flags2 |= AV_CODEC_FLAG2_FAST;
            avcodec_open2(codecCtx_, codec, nullptr);
            avFrame_ = av_frame_alloc();
            avPkt_ = av_packet_alloc();
        }

        if (enableAudio_) {
            audioOut_ = new QProcess(this);
            audioOut_->start(QStringLiteral("pw-cat"), {
                QStringLiteral("--playback"), QStringLiteral("--raw"),
                QStringLiteral("--rate"), QStringLiteral("48000"),
                QStringLiteral("--channels"), QStringLiteral("2"),
                QStringLiteral("--format"), QStringLiteral("s16"),
                QStringLiteral("-")
            });
        }

        connectAttempts_ = 0;
        QTimer::singleShot(850, this, &PhoneWindow::connectSockets);
    }

    void resetSockets() {
        for (auto **sp : {&videoSock_, &audioSock_, &controlSock_}) {
            if (*sp) { (*sp)->disconnect(); (*sp)->abort(); (*sp)->deleteLater(); *sp = nullptr; }
        }
        videoBuf_.clear();
        audioBuf_.clear();
        videoHeaderDone_ = false;
        audioHeaderDone_ = false;
    }

    void connectSockets() {
        resetSockets();
        videoSock_ = new QTcpSocket(this);
        videoSock_->connectToHost(QStringLiteral("127.0.0.1"), port_);
        if (!videoSock_->waitForConnected(1000)) {
            retryConnect();
            return;
        }
        if (enableAudio_) {
            audioSock_ = new QTcpSocket(this);
            audioSock_->connectToHost(QStringLiteral("127.0.0.1"), port_);
            if (!audioSock_->waitForConnected(1000)) { retryConnect(); return; }
        }
        controlSock_ = new QTcpSocket(this);
        controlSock_->connectToHost(QStringLiteral("127.0.0.1"), port_);
        if (!controlSock_->waitForConnected(1000)) { retryConnect(); return; }

        // Esperar el dummy byte: si adb forward cerró porque el server aún no escuchaba, reintentar
        if (!videoSock_->waitForReadyRead(1200) || videoSock_->bytesAvailable() == 0) {
            retryConnect();
            return;
        }

        if (audioSock_) connect(audioSock_, &QTcpSocket::readyRead, this, &PhoneWindow::onAudioData);
        connect(videoSock_, &QTcpSocket::readyRead, this, &PhoneWindow::onVideoData);
        connect(videoSock_, &QTcpSocket::disconnected, this, [this] {
            canvas_->setStatus(QStringLiteral("Desconectado"));
        });
        onVideoData();
        if (audioSock_ && audioSock_->bytesAvailable() > 0) onAudioData();

        // Aplicar estado inicial de pantalla física
        if (wantScreenOff_ && !startLocked_) {
            QTimer::singleShot(250, this, [this] { setPhysicalScreen(false); });
        } else if (wantScreenOff_ && startLocked_) {
            unlockTimer_ = new QTimer(this);
            unlockTimer_->setInterval(1000);
            connect(unlockTimer_, &QTimer::timeout, this, &PhoneWindow::checkUnlock);
            unlockTimer_->start();
        }
    }

    void retryConnect() {
        resetSockets();
        if (++connectAttempts_ < 15) {
            QTimer::singleShot(250, this, &PhoneWindow::connectSockets);
        } else {
            canvas_->setStatus(QStringLiteral("No se pudo conectar con el teléfono"));
        }
    }

    void onVideoData() {
        videoBuf_.append(videoSock_->readAll());
        if (!videoHeaderDone_) {
            // scrcpy 5.0.1: 1 dummy + 64 device_name + 4 codec + 4 flags + 4 w + 4 h = 81 bytes
            if (videoBuf_.size() < 81) return;
            const QString dev = QString::fromUtf8(videoBuf_.mid(1, 64).split('\0').first()).trimmed();
            if (!dev.isEmpty()) { setWindowTitle(dev); if (titleBar_) titleBar_->setTitleText(dev); }
            videoBuf_.remove(0, 81);
            videoHeaderDone_ = true;
        }
        while (videoBuf_.size() >= 12) {
            uint64_t pts = qFromBigEndian<uint64_t>(reinterpret_cast<const uchar *>(videoBuf_.constData()));
            uint32_t pktSize = qFromBigEndian<uint32_t>(reinterpret_cast<const uchar *>(videoBuf_.constData() + 8));
            if (videoBuf_.size() < static_cast<qsizetype>(12 + pktSize)) break;
            if (pktSize > 0 && codecCtx_) {
                const bool isConfig = (pts & (1ULL << 62)) != 0 || (pts & (1ULL << 63)) != 0;
                if (isConfig) {
                    pendingConfig_ = videoBuf_.mid(12, pktSize);
                } else {
                    QByteArray payload;
                    if (!pendingConfig_.isEmpty()) {
                        payload = pendingConfig_;
                        payload.append(videoBuf_.constData() + 12, pktSize);
                        pendingConfig_.clear();
                    } else {
                        payload = videoBuf_.mid(12, pktSize);
                    }
                    decodePacket(payload);
                }
            }
            videoBuf_.remove(0, 12 + pktSize);
        }
    }

    void decodePacket(const QByteArray &data) {
        if (!codecCtx_ || !avPkt_ || !avFrame_) return;
        av_packet_unref(avPkt_);
        if (av_new_packet(avPkt_, static_cast<int>(data.size())) < 0) return;
        std::memcpy(avPkt_->data, data.constData(), static_cast<size_t>(data.size()));
        if (avcodec_send_packet(codecCtx_, avPkt_) < 0) return;

        while (avcodec_receive_frame(codecCtx_, avFrame_) == 0) {
            const int w = avFrame_->width;
            const int h = avFrame_->height;
            if (w <= 0 || h <= 0) continue;
            swsCtx_ = sws_getCachedContext(
                swsCtx_, w, h, static_cast<AVPixelFormat>(avFrame_->format),
                w, h, AV_PIX_FMT_BGRA, SWS_BILINEAR, nullptr, nullptr, nullptr);
            if (!swsCtx_) continue;

            // Buffer alineado a 32 bytes + padding extra para evitar desbordes SIMD en sws_scale
            const int stride = ((w * 4) + 31) & ~31;
            const int needed = stride * h + 64;
            if (rgbBuf_.size() < needed) rgbBuf_.resize(needed);
            uint8_t *dstData[4] = { reinterpret_cast<uint8_t *>(rgbBuf_.data()), nullptr, nullptr, nullptr };
            int dstLinesize[4] = { stride, 0, 0, 0 };
            sws_scale(swsCtx_, avFrame_->data, avFrame_->linesize, 0, h, dstData, dstLinesize);

            QImage img(w, h, QImage::Format_RGB32);
            for (int y = 0; y < h; ++y) {
                std::memcpy(img.scanLine(y), rgbBuf_.constData() + y * stride, static_cast<size_t>(w) * 4);
            }
            canvas_->setFrame(img);

            if (!testGrab_.isEmpty() && ++frameCount_ == 2) {
                qInfo("FRAME_OK %dx%d", w, h);
                QTimer::singleShot(120, this, [this] {
                    this->grab().save(testGrab_);
                    close();
                });
            }
        }
    }

    void onAudioData() {
        audioBuf_.append(audioSock_->readAll());
        if (!audioHeaderDone_) {
            if (audioBuf_.size() < 4) return;
            audioBuf_.remove(0, 4);
            audioHeaderDone_ = true;
        }
        while (audioBuf_.size() >= 12) {
            uint32_t pktSize = qFromBigEndian<uint32_t>(reinterpret_cast<const uchar *>(audioBuf_.constData() + 8));
            if (audioBuf_.size() < static_cast<qsizetype>(12 + pktSize)) break;
            if (pktSize > 0 && audioOut_ && audioOut_->state() == QProcess::Running) {
                audioOut_->write(audioBuf_.constData() + 12, pktSize);
            }
            audioBuf_.remove(0, 12 + pktSize);
        }
    }

    void sendControl(const QByteArray &msg) {
        if (controlSock_ && controlSock_->state() == QAbstractSocket::ConnectedState) {
            controlSock_->write(msg);
            controlSock_->flush();
        }
    }

    void sendKeycode(uint32_t kc) {
        for (uint8_t act : {ACTION_DOWN, ACTION_UP}) {
            QByteArray m;
            m.append(static_cast<char>(MSG_INJECT_KEYCODE));
            m.append(static_cast<char>(act));
            appendU32(m, kc);
            appendU32(m, 0);
            appendU32(m, 0);
            sendControl(m);
        }
    }

    void sendText(const QString &text) {
        const QByteArray u = text.toUtf8();
        QByteArray m;
        m.append(static_cast<char>(MSG_INJECT_TEXT));
        appendU32(m, static_cast<uint32_t>(u.size()));
        m.append(u);
        sendControl(m);
    }

    void sendPaste(const QString &text) {
        const QByteArray u = text.toUtf8();
        QByteArray m;
        m.append(static_cast<char>(MSG_SET_CLIPBOARD));
        appendU64(m, ++clipSeq_);
        m.append(static_cast<char>(1)); // paste = true
        appendU32(m, static_cast<uint32_t>(u.size()));
        m.append(u);
        sendControl(m);
    }

    void sendTouch(uint8_t action, int x, int y, int w, int h) {
        QByteArray m;
        m.append(static_cast<char>(MSG_INJECT_TOUCH));
        m.append(static_cast<char>(action));
        appendU64(m, static_cast<uint64_t>(-1)); // POINTER_ID_MOUSE
        appendI32(m, x);
        appendI32(m, y);
        appendU16(m, static_cast<uint16_t>(w));
        appendU16(m, static_cast<uint16_t>(h));
        appendU16(m, action == ACTION_UP ? 0 : 0xFFFF);
        appendU32(m, 1); // PRIMARY
        appendU32(m, action == ACTION_UP ? 0 : 1);
        sendControl(m);
    }

    void sendScroll(int x, int y, int w, int h, float hx, float hy) {
        auto toI16 = [](float v) -> uint16_t {
            float c = std::clamp(v / 16.0f, -1.0f, 1.0f);
            int32_t iv = static_cast<int32_t>(std::round(c * 32767.0f));
            return static_cast<uint16_t>(static_cast<int16_t>(std::clamp(iv, -32768, 32767)));
        };
        QByteArray m;
        m.append(static_cast<char>(MSG_INJECT_SCROLL));
        appendI32(m, x);
        appendI32(m, y);
        appendU16(m, static_cast<uint16_t>(w));
        appendU16(m, static_cast<uint16_t>(h));
        appendU16(m, toI16(hx));
        appendU16(m, toI16(hy));
        appendU32(m, 0);
        sendControl(m);
    }

    void setPhysicalScreen(bool on) {
        QByteArray m;
        m.append(static_cast<char>(MSG_SET_DISPLAY_POWER));
        m.append(static_cast<char>(on ? 1 : 0));
        sendControl(m);
        physicalOff_ = !on;
        btnPower_->setChecked(physicalOff_);
    }

    void togglePhysicalScreen() {
        setPhysicalScreen(physicalOff_);
    }

    void checkUnlock() {
        if (++unlockChecks_ > 60) { unlockTimer_->stop(); return; }
        auto *p = new QProcess(this);
        connect(p, &QProcess::finished, this, [this, p](int code) {
            if (code != 0) {
                unlockTimer_->stop();
                setPhysicalScreen(false);
            }
            p->deleteLater();
        });
        p->start(adb_, {QStringLiteral("-s"), serial_, QStringLiteral("shell"),
                        QStringLiteral("dumpsys trust 2>/dev/null | grep -q 'deviceLocked=1' || dumpsys window policy 2>/dev/null | grep -q 'showing=true'")});
    }

    void cleanup() {
        if (cleaned_) return;
        cleaned_ = true;
        if (controlSock_ && controlSock_->state() == QAbstractSocket::ConnectedState && physicalOff_) {
            setPhysicalScreen(true);
            controlSock_->waitForBytesWritten(100);
        }
        if (videoSock_) videoSock_->close();
        if (audioSock_) audioSock_->close();
        if (controlSock_) controlSock_->close();
        if (swsCtx_) { sws_freeContext(swsCtx_); swsCtx_ = nullptr; }
        if (avFrame_) { av_frame_free(&avFrame_); }
        if (avPkt_) { av_packet_free(&avPkt_); }
        if (codecCtx_) { avcodec_free_context(&codecCtx_); }
        if (audioOut_) { audioOut_->terminate(); audioOut_->waitForFinished(300); audioOut_->kill(); }
        if (serverProc_) { serverProc_->terminate(); serverProc_->waitForFinished(300); serverProc_->kill(); }
        if (port_ > 0) {
            QProcess::execute(adb_, {QStringLiteral("-s"), serial_, QStringLiteral("forward"),
                                     QStringLiteral("--remove"), QStringLiteral("tcp:%1").arg(port_)});
        }
    }

    QString adb_, serverJar_, serial_, scid_, testGrab_;
    bool enableAudio_ = true, wantScreenOff_ = true, startLocked_ = false, stayAwake_ = true;
    int maxSize_ = 1080, maxFps_ = 60, port_ = 0, connectAttempts_ = 0, unlockChecks_ = 0, frameCount_ = 0;
    bool videoHeaderDone_ = false, audioHeaderDone_ = false, physicalOff_ = false, cleaned_ = false;
    uint64_t clipSeq_ = 0;

    VitrumTitleBar *titleBar_ = nullptr;
    PhoneCanvas *canvas_ = nullptr;
    QToolButton *btnPower_ = nullptr;
    QTcpSocket *videoSock_ = nullptr;
    QTcpSocket *audioSock_ = nullptr;
    QTcpSocket *controlSock_ = nullptr;
    QProcess *serverProc_ = nullptr;
    QProcess *audioOut_ = nullptr;
    QTimer *unlockTimer_ = nullptr;
    AVCodecContext *codecCtx_ = nullptr;
    AVFrame *avFrame_ = nullptr;
    AVPacket *avPkt_ = nullptr;
    SwsContext *swsCtx_ = nullptr;
    QByteArray videoBuf_, audioBuf_, pendingConfig_, rgbBuf_;
};

} // namespace

int main(int argc, char *argv[]) {
    QApplication app(argc, argv);
    app.setDesktopFileName(QStringLiteral("org.vitrum.telefono"));

    QString adb = QStringLiteral("/usr/bin/adb");
    QString serverJar, serial, title = QStringLiteral("Duplicación del teléfono"), testGrab;
    bool audio = true, screenOff = true, startLocked = false, stayAwake = true;
    int maxSize = 1080, maxFps = 60;

    for (int i = 1; i < argc; ++i) {
        const QString a = QString::fromLocal8Bit(argv[i]);
        auto next = [&]() { return (i + 1 < argc) ? QString::fromLocal8Bit(argv[++i]) : QString(); };
        if (a == QStringLiteral("--adb")) adb = next();
        else if (a == QStringLiteral("--server")) serverJar = next();
        else if (a == QStringLiteral("--serial")) serial = next();
        else if (a == QStringLiteral("--title")) title = next();
        else if (a == QStringLiteral("--no-audio")) audio = false;
        else if (a == QStringLiteral("--no-screen-off")) screenOff = false;
        else if (a == QStringLiteral("--start-locked")) startLocked = true;
        else if (a == QStringLiteral("--no-stay-awake")) stayAwake = false;
        else if (a == QStringLiteral("--max-size")) maxSize = next().toInt();
        else if (a == QStringLiteral("--max-fps")) maxFps = next().toInt();
        else if (a == QStringLiteral("--test-grab")) testGrab = next();
    }

    if (serverJar.isEmpty() || serial.isEmpty()) return 1;

    PhoneWindow win(adb, serverJar, serial, title, audio, screenOff, startLocked, maxSize, maxFps, stayAwake, testGrab);
    win.show();
    return app.exec();
}

#include "main.moc"
