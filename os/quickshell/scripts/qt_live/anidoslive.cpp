// Live Qt6 palette & color-scheme watcher for AnidOS.
// Uses only public Qt6 Gui/Core APIs; updates open QGuiApplication and
// QApplication windows immediately when qt6ct's impasto.conf changes.

#include <QColor>
#include <QCoreApplication>
#include <QDir>
#include <QEvent>
#include <QFile>
#include <QFileSystemWatcher>
#include <QGenericPlugin>
#include <QGuiApplication>
#include <QPalette>
#include <QStyleHints>
#include <QTextStream>
#include <QTimer>

#include <dlfcn.h>

namespace {

static const QPalette::ColorRole kRoles[] = {
    QPalette::WindowText,
    QPalette::Button,
    QPalette::Light,
    QPalette::Midlight,
    QPalette::Dark,
    QPalette::Mid,
    QPalette::Text,
    QPalette::BrightText,
    QPalette::ButtonText,
    QPalette::Base,
    QPalette::Window,
    QPalette::Shadow,
    QPalette::Highlight,
    QPalette::HighlightedText,
    QPalette::Link,
    QPalette::LinkVisited,
    QPalette::AlternateBase,
    QPalette::NoRole,
    QPalette::ToolTipBase,
    QPalette::ToolTipText,
    QPalette::PlaceholderText,
    QPalette::Accent,
};

static bool applyColorGroup(QPalette &pal, QPalette::ColorGroup group, const QString &csv)
{
    const QStringList parts = csv.split(QLatin1Char(','), Qt::SkipEmptyParts);
    if (parts.isEmpty())
        return false;
    const int count = qMin<int>(parts.size(), sizeof(kRoles) / sizeof(kRoles[0]));
    for (int i = 0; i < count; ++i) {
        if (kRoles[i] == QPalette::NoRole)
            continue;
        const QColor col = QColor::fromString(parts[i].trimmed());
        if (col.isValid())
            pal.setColor(group, kRoles[i], col);
    }
    return true;
}

class LiveWatcher : public QObject
{
public:
    explicit LiveWatcher(QObject *parent = nullptr)
        : QObject(parent)
    {
        const QString xdgConfig = qEnvironmentVariable("XDG_CONFIG_HOME",
                                                          QDir::homePath() + QStringLiteral("/.config"));
        m_qt6ctDir = xdgConfig + QStringLiteral("/qt6ct");
        m_colorsDir = m_qt6ctDir + QStringLiteral("/colors");
        m_schemePath = m_colorsDir + QStringLiteral("/impasto.conf");

        m_debounce.setSingleShot(true);
        m_debounce.setInterval(60);
        connect(&m_debounce, &QTimer::timeout, this, &LiveWatcher::reload);

        connect(&m_watcher, &QFileSystemWatcher::directoryChanged, this, [this](const QString &) {
            rearmPaths();
            m_debounce.start();
        });
        connect(&m_watcher, &QFileSystemWatcher::fileChanged, this, [this](const QString &) {
            rearmPaths();
            m_debounce.start();
        });

        rearmPaths();
        QTimer::singleShot(0, this, &LiveWatcher::reload);
    }

private:
    void rearmPaths()
    {
        for (const QString &dir : { m_qt6ctDir, m_colorsDir }) {
            if (QDir(dir).exists() && !m_watcher.directories().contains(dir))
                m_watcher.addPath(dir);
        }
        if (QFile::exists(m_schemePath) && !m_watcher.files().contains(m_schemePath))
            m_watcher.addPath(m_schemePath);
    }

    void reload()
    {
        rearmPaths();
        QFile file(m_schemePath);
        if (!file.open(QIODevice::ReadOnly | QIODevice::Text))
            return;

        QString activeCsv, disabledCsv, inactiveCsv;
        QTextStream in(&file);
        while (!in.atEnd()) {
            const QString line = in.readLine().trimmed();
            if (line.startsWith(QLatin1String("active_colors=")))
                activeCsv = line.mid(14);
            else if (line.startsWith(QLatin1String("disabled_colors=")))
                disabledCsv = line.mid(16);
            else if (line.startsWith(QLatin1String("inactive_colors=")))
                inactiveCsv = line.mid(16);
        }

        QPalette pal;
        bool ok = false;
        if (!activeCsv.isEmpty())
            ok |= applyColorGroup(pal, QPalette::Active, activeCsv);
        if (!disabledCsv.isEmpty())
            ok |= applyColorGroup(pal, QPalette::Disabled, disabledCsv);
        if (!inactiveCsv.isEmpty())
            ok |= applyColorGroup(pal, QPalette::Inactive, inactiveCsv);
        if (!ok)
            return;

        const QColor win = pal.color(QPalette::Active, QPalette::Window);
        const double lum = 0.2126 * win.redF() + 0.7152 * win.greenF() + 0.0722 * win.blueF();
        if (auto *hints = QGuiApplication::styleHints())
            hints->setColorScheme(lum > 0.48 ? Qt::ColorScheme::Light : Qt::ColorScheme::Dark);

        QGuiApplication::setPalette(pal);

        auto *app = QCoreApplication::instance();
        if (app && app->inherits("QApplication")) {
            using SetPaletteFn = void (*)(const QPalette &, const char *);
            auto fn = reinterpret_cast<SetPaletteFn>(
                dlsym(RTLD_DEFAULT, "_ZN12QApplication10setPaletteERK8QPalettePKc"));
            if (fn)
                fn(pal, nullptr);
        }
        if (app) {
            QEvent ev(QEvent::ApplicationPaletteChange);
            QCoreApplication::sendEvent(app, &ev);
        }
    }

    QString m_qt6ctDir;
    QString m_colorsDir;
    QString m_schemePath;
    QFileSystemWatcher m_watcher;
    QTimer m_debounce;
};

class AnidOSLivePlugin : public QGenericPlugin
{
    Q_OBJECT
    Q_PLUGIN_METADATA(IID "org.qt-project.Qt.QGenericPluginFactoryInterface" FILE "anidoslive.json")

public:
    explicit AnidOSLivePlugin(QObject *parent = nullptr)
        : QGenericPlugin(parent)
    {}

    QObject *create(const QString &name, const QString &) override
    {
        if (name.compare(QLatin1String("anidoslive"), Qt::CaseInsensitive) != 0)
            return nullptr;
        // Skip Quickshell itself (it reads Theme.qml directly).
        if (QCoreApplication::applicationName().contains(QLatin1String("quickshell"), Qt::CaseInsensitive))
            return nullptr;
        return new LiveWatcher(QCoreApplication::instance());
    }
};

} // namespace

#include "anidoslive.moc"
