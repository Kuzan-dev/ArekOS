// Vitrum: servidor del protocolo org_kde_kwin_contrast dentro del efecto.
// KWin 6.8 lo quitó (el contraste pasó a ser global), pero las apps de KDE (KWindowEffects) lo siguen enviando
// si el compositor lo ofrece. vitrum-shell lo usa para pasar a vitrumblur el material de cada superficie
// (saturación, contraste y, en la intensidad, radio de esquina + tinte), así que el efecto lo ofrece él mismo.
#pragma once

#include <QHash>
#include <QObject>

#include <qwayland-server-contrast.h>

namespace KWin
{
class Display;
class SurfaceInterface;

struct VitrumContrastParams
{
    qreal contrast = 1.0;
    qreal intensity = 1.0;
    qreal saturation = 1.0;
};

class VitrumContrastManager : public QObject, public QtWaylandServer::org_kde_kwin_contrast_manager
{
    Q_OBJECT
public:
    // único para todo KWin: se crea con el primer efecto y no se retira (si el efecto se descarga, solo deja de usarse)
    static VitrumContrastManager *instance(Display *display);

    const VitrumContrastParams *params(SurfaceInterface *surface) const;
    void set(SurfaceInterface *surface, const VitrumContrastParams &params);
    void unset(SurfaceInterface *surface);

Q_SIGNALS:
    void changed(SurfaceInterface *surface);

protected:
    void org_kde_kwin_contrast_manager_create(Resource *resource, uint32_t id, wl_resource *surface) override;
    void org_kde_kwin_contrast_manager_unset(Resource *resource, wl_resource *surface) override;

private:
    explicit VitrumContrastManager(Display *display);
    QHash<SurfaceInterface *, VitrumContrastParams> m_params;
};

}
