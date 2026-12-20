/* NadbineOS 安装器幻灯片
 * 由 branding.desc 的 slideshow: "show.qml" 引用。
 * 只放一张静态品牌图 + 标题，避免依赖外部资源与复杂动画。
 */
import QtQuick 2.15;
import calamares.slideshow 1.0;

Presentation
{
    id: presentation

    Slide {
        Image {
            id: slideBackground
            anchors.fill: parent
            source: "slide1.png"
            fillMode: Image.PreserveAspectCrop
            smooth: true
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 28
            text: qsTr("NadbineOS 1.0 Dorado")
            color: "#FFFFFF"
            font.pixelSize: 24
            style: Text.Outline
            styleColor: "#121B3E"
        }
    }
}
