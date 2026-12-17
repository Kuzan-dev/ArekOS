#include "vitrumcontrast.h"

#include "wayland/display.h"
#include "wayland/surface.h"

#include <QCoreApplication>
#include <QPointer>

namespace KWin
{

namespace
{
// un objeto org_kde_kwin_contrast: guarda lo pendiente y lo aplica en commit
class VitrumContrast : public QtWaylandServer::org_kde_kwin_contrast
{
public:
    VitrumContrast(VitrumContrastManager *manager, SurfaceInterface *surface, wl_client *client, uint32_t id, int version)
        : QtWaylandServer::org_kde_kwin_contrast(client, id, version)
        , m_manager(manager)
        , m_surface(surface)
    {
    }

protected:
    void org_kde_kwin_contrast_commit(Resource *) override
    {
        if (m_surface && m_manager) {
            m_manager->set(m_surface, m_pending);
        }
    }
    void org_kde_kwin_contrast_set_region(Resource *, wl_resource *) override
    {
    }
    void org_kde_kwin_contrast_set_contrast(Resource *, wl_fixed_t v) override
    {
        m_pending.contrast = wl_fixed_to_double(v);
    }
    void org_kde_kwin_contrast_set_intensity(Resource *, wl_fixed_t v) override
    {
        m_pending.intensity = wl_fixed_to_double(v);
    }
    void org_kde_kwin_contrast_set_saturation(Resource *, wl_fixed_t v) override
    {
        m_pending.saturation = wl_fixed_to_double(v);
    }
    void org_kde_kwin_contrast_set_frost(Resource *, int, int, int, int) override
    {
    }
    void org_kde_kwin_contrast_unset_frost(Resource *) override
    {
    }
    void org_kde_kwin_contrast_release(Resource *resource) override
    {
        wl_resource_destroy(resource->handle);
    }
    void org_kde_kwin_contrast_destroy_resource(Resource *) override
    {
        delete this;
    }

private:
    QPointer<VitrumContrastManager> m_manager;
    QPointer<SurfaceInterface> m_surface;
    VitrumContrastParams m_pending;
};
}

VitrumContrastManager *VitrumContrastManager::instance(Display *display)
{
    static QPointer<VitrumContrastManager> s_instance;
    if (!s_instance) {
        s_instance = new VitrumContrastManager(display);
    }
    return s_instance;
}

VitrumContrastManager::VitrumContrastManager(Display *display)
    : QObject(QCoreApplication::instance())
    , QtWaylandServer::org_kde_kwin_contrast_manager(*display, 2)
{
}

const VitrumContrastParams *VitrumContrastManager::params(SurfaceInterface *surface) const
{
    const auto it = m_params.constFind(surface);
    return it == m_params.constEnd() ? nullptr : &*it;
}

void VitrumContrastManager::set(SurfaceInterface *surface, const VitrumContrastParams &params)
{
    if (!m_params.contains(surface)) {
        connect(surface, &QObject::destroyed, this, [this, surface]() {
            m_params.remove(surface);
        });
    }
    m_params[surface] = params;
    Q_EMIT changed(surface);
}

void VitrumContrastManager::unset(SurfaceInterface *surface)
{
    if (m_params.remove(surface)) {
        Q_EMIT changed(surface);
    }
}

void VitrumContrastManager::org_kde_kwin_contrast_manager_create(Resource *resource, uint32_t id, wl_resource *surface)
{
    SurfaceInterface *s = SurfaceInterface::get(surface);
    if (!s) {
        wl_resource_post_error(resource->handle, 0, "Invalid surface");
        return;
    }
    new VitrumContrast(this, s, resource->client(), id, resource->version());
}

void VitrumContrastManager::org_kde_kwin_contrast_manager_unset(Resource *resource, wl_resource *surface)
{
    if (SurfaceInterface *s = SurfaceInterface::get(surface)) {
        unset(s);
    }
}

}

#include "moc_vitrumcontrast.cpp"
