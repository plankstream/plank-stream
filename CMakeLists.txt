cmake_minimum_required(VERSION 3.30)

project(PlankStream VERSION 0.1.0 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

set(QT_MIN_VERSION "6.11.0")
set(KF6_MIN_VERSION "6.14.0")

find_package(ECM ${KF6_MIN_VERSION} REQUIRED NO_MODULE)
set(CMAKE_MODULE_PATH ${ECM_MODULE_PATH} "${CMAKE_SOURCE_DIR}/cmake")

include(KDEInstallDirs)
include(KDECMakeSettings)
include(KDECompilerSettings NO_POLICY_SCOPE)
include(ECMQmlModule)
include(ECMFindQmlModule)
include(FeatureSummary)

find_package(Qt6 ${QT_MIN_VERSION} REQUIRED COMPONENTS
    Core
    Gui
    Qml
    Quick
    QuickControls2
    Multimedia
    Concurrent
    DBus
    Network
)

find_package(KF6 ${KF6_MIN_VERSION} REQUIRED COMPONENTS
    Config
    CoreAddons
    I18n
    Kirigami
    KIO
)

# The second player, for sending Dolby sound untouched to a soundbar or receiver
find_package(MpvQt 1.0)
set_package_properties(MpvQt PROPERTIES
    TYPE OPTIONAL
    PURPOSE "Sending Dolby and DTS sound untouched to a soundbar or receiver"
)

ecm_find_qmlmodule(org.kde.bigscreen.ui 1.0)
ecm_find_qmlmodule(QtMultimedia)

add_subdirectory(app)

install(FILES io.github.plankstream.PlankStream.metainfo.xml DESTINATION ${KDE_INSTALL_METAINFODIR})
install(FILES io.github.plankstream.PlankStream.svg DESTINATION ${KDE_INSTALL_FULL_ICONDIR}/hicolor/scalable/apps/)

# The Cockpit page, packaged on its own as cockpit-plank-stream
install(FILES cockpit/manifest.json cockpit/index.html cockpit/app.js cockpit/app.css
        DESTINATION ${KDE_INSTALL_DATADIR}/cockpit/plank-stream)

ki18n_install(po)

feature_summary(WHAT ALL INCLUDE_QUIET_PACKAGES FATAL_ON_MISSING_REQUIRED_PACKAGES)
