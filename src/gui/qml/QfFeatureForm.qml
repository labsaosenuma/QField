import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import QtQml.Models
import QtQml
import QtCharts
import QtWebView
import org.qgis
import org.qfield.core
import org.qfield.gui

/**
 * \ingroup qml_gui
 */
Page {
  id: form

  signal confirmed
  signal cancelled
  signal temporaryStored
  signal valueChanged(var field, var oldValue, var newValue)
  signal created
  signal saved
  signal aboutToSave

  signal toolbarDragged(var deltaX, var deltaY)
  signal toolbarDragAcquired
  signal toolbarDragReleased

  signal requestGeometry(var item, var layer)
  signal requestBarcode(var item)
  signal requestJumpToPoint(var center, real scale, bool handleMargins)

  property QfDigitizingToolbar digitizingToolbar
  property QfCodeReader codeReader

  property QfAttributeFormModel model

  property alias currentTab: swipeView.currentIndex
  property alias toolbarVisible: toolbar.visible
  //! if embedded form called by RelationEditor or RelationReferenceWidget
  property bool embedded: false
  property int embeddedLevel: 0
  //setupOnly means data would be neither saved nor cleared (feature creation is handled elsewhere like e.g. in the tracking)
  property bool setupOnly: false
  property bool featureCreated: false
  property bool isVertical: false
  property bool isDraggable: false

  property double topMargin: 0.0
  property double leftMargin: 0.0
  property double rightMargin: 0.0
  property double bottomMargin: 0.0

  function requestCancel() {
    if (!qfieldSettings.autoSave) {
      cancelDialog.open();
    } else if (form.state === 'Add' && !setupOnly) {
      // aosenuma: con el guardado automático, el bote de basura de un registro nuevo lo borraba sin preguntar.
      Qt.inputMethod.hide();
      borrarNuevoDialog.open();
    } else {
      cancel();
    }
  }

  /**
   * aosenuma: error de QField 4.3 con el guardado automático. Si el formulario dice que ya creó su registro y el
   * registro no tiene identificador (no existe), el siguiente guardado intentaría actualizar uno que no existe y el
   * registro nuevo no se guardaría («No se pueden guardar los cambios»). Se corrige para que se cree. Nunca borra nada.
   */
  function corregirCreadoSinRegistro() {
    if (!featureCreated || form.state !== 'Add' || !model || !model.featureModel)
      return;
    const id = Number(model.featureModel.feature.id);
    if (isFinite(id) && id < 0) {
      featureCreated = false;
      console.warn("aosenuma: el formulario decía que ya había creado el registro sin que existiera; se corrigió para que se guarde.");
    }
  }

  //! aosenuma: borra el registro nuevo que el guardado automático ya había creado, y lo agregado en campo a él.
  function borrarRegistroCreado() {
    const capa = model.featureModel.currentLayer;
    const registro = capa ? QfPreguntasCampo.registroDe(capa, model.featureModel.feature) : '';
    const borrado = model.deleteFeature();
    if (borrado && registro !== '' && preguntasCampo.disponible && !QfPreguntasCampo.borrarRegistro(qgisProject, registro))
      console.warn("aosenuma: se borró el registro, pero no sus preguntas y notas de campo.");
    return borrado;
  }

  /**
   * aosenuma: lo que sigue a crear un registro nuevo, se haya creado aquí (save) o fuera, al trazar con el guardado
   * automático: la ubicación del teléfono y lo contestado en las preguntas de campo mientras se capturaba.
   */
  function registroCreado() {
    preguntasCampo.cargar(false);
    const conUbicacion = preguntasCampo.ubicacionAlCrear();
    if (!preguntasCampo.persistir()) {
      displayToast(qsTr("El registro se guardó, pero no las preguntas ni las notas de campo"), 'error');
    } else if (preguntasCampo.disponible && !conUbicacion) {
      displayToast(qsTr("El registro se guardó sin la ubicación del teléfono: enciende el GPS y márcala al final del formulario, en «Ubicación del teléfono»"), 'warning');
    }
  }

  function resetTabs() {
    tabRow.currentIndex = 0;
    if (contentRepeater.itemAt(0) && contentRepeater.itemAt(0).length > 0) {
      contentRepeater.itemAt(0).children[0].contentY = 0;
    }
  }

  clip: true
  states: [
    State {
      name: 'ReadOnly'
    },
    State {
      name: 'Edit'
    },
    State {
      name: 'Add'
    }
  ]

  /**
   * This is a relay to forward private signals to internal components.
   */
  QtObject {
    id: master

    /**
     * When set to true, changed value signals are ignored to avoid double feature creation / save when in fast editing mode
     */
    property bool ignoreChanges: false
  }

  ColumnLayout {
    id: container
    anchors.fill: parent
    anchors.leftMargin: form.leftMargin
    anchors.rightMargin: form.rightMargin

    QfTabBar {
      id: tabRow
      objectName: "tabRow"
      visible: form.model.hasTabs
      model: form.model.hasTabs ? form.model : 0
      Layout.fillWidth: true
      Layout.preferredHeight: defaultHeight

      delegate: TabButton {
        id: tabButton

        property bool isCurrentIndex: index == tabRow.currentIndex
        property bool constraintHardValid: !!ConstraintHardValid
        property bool constraintSoftValid: !!ConstraintSoftValid

        objectName: "tabRowdDelegate_" + index
        text: Name
        topPadding: 0
        bottomPadding: 0
        leftPadding: !form.model.isWizard && (!ConstraintHardValid || !ConstraintSoftValid) ? 22 : 8
        rightPadding: 8
        width: form.model.isWizard ? tabRow.width : contentItem.width + leftPadding + rightPadding
        height: 48

        onClicked: {
          tabRow.currentIndex = index;
        }

        background: Rectangle {
          implicitWidth: parent.width
          implicitHeight: parent.height
          color: "transparent"

          Rectangle {
            anchors.left: parent.left
            anchors.leftMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            width: 10
            height: 10
            radius: 5
            color: !ConstraintHardValid ? QfTheme.errorColor : QfTheme.warningColor
            visible: !form.model.isWizard && (!ConstraintHardValid || !ConstraintSoftValid)
          }
        }

        contentItem: Text {
          id: tabText
          // Make sure the width is derived from the text so we can get wider
          // than the parent item and the Flickable is useful
          width: form.model.isWizard ? parent.width : paintedWidth
          height: parent.height
          leftPadding: form.model.isWizard ? 4 : 0
          text: tabButton.text
          color: !tabButton.enabled ? QfTheme.mainTextDisabledColor : tabButton.down ? Qt.darker(QfTheme.mainColor, 1.5) : isCurrentIndex ? QfTheme.mainColor : QfTheme.mainTextColor
          font.pointSize: QfTheme.tipFont.pointSize
          font.weight: isCurrentIndex ? Font.DemiBold : Font.Normal

          horizontalAlignment: form.model.isWizard ? Text.AlignLeft : Text.AlignHCenter
          verticalAlignment: Text.AlignVCenter
        }
      }

      onCurrentIndexChanged: {
        if (swipeView.currentIndex != tabRow.currentIndex) {
          swipeView.currentIndex = Math.min(tabRow.currentIndex, count - 1);
        }
      }
    }

    /**
     * The main form content area
     */
    SwipeView {
      id: swipeView
      Layout.fillWidth: true
      Layout.fillHeight: true
      currentIndex: tabRow.currentIndex
      onCurrentIndexChanged: {
        if (tabRow.currentIndex != swipeView.currentIndex) {
          tabRow.currentIndex = Math.min(swipeView.currentIndex, count - 1);
        }
      }
      clip: true

      Repeater {
        id: contentRepeater
        // One page per tab in tabbed forms, 1 page in auto forms
        model: form.model.hasTabs ? form.model : 1

        Loader {
          id: contentLoader

          property bool activeNeeded: SwipeView.isCurrentItem || SwipeView.isNextItem || SwipeView.isPreviousItem || SwipeView.index == swipeView.currentIndex
          onActiveNeededChanged: {
            if (activeNeeded && !active) {
              active = true;
            }
          }
          active: false
          asynchronous: false

          sourceComponent: Flickable {
            id: contentView

            property int contentIndex: index

            width: form.width - form.leftMargin - form.rightMargin
            contentWidth: content.width
            contentHeight: content.height
            bottomMargin: form.bottomMargin + (form.model.isWizard ? wizardNavigationContainer.height : 0)
            clip: true
            ScrollBar.vertical: QfScrollBar {}
            boundsBehavior: Flickable.StopAtBounds

            Rectangle {
              anchors.fill: parent
              color: QfTheme.mainBackgroundColor
            }

            Flow {
              id: content
              width: form.width - form.leftMargin - form.rightMargin
              bottomPadding: 10

              QfSubModel {
                id: contentModel
                model: form.model
                rootIndex: form.model.index(form.model.hasTabs ? contentIndex : -1, 0)
              }

              Repeater {
                // Note: digitizing a child geometry will temporarily hide the feature form,
                // we need to preserve items so signal connections are kept alive
                model: form.model.hasTabs ? contentModel : form.model
                objectName: "fieldRepeater"
                delegate: fieldItem
              }

              // aosenuma: preguntas y notas agregadas en campo, al final de la última pestaña.
              Loader {
                width: content.width
                active: preguntasCampo.disponible && (!form.model.hasTabs || contentIndex === tabRow.count - 1)
                sourceComponent: QfPreguntasCampoSeccion {
                  width: content.width
                  estado: preguntasCampo
                  editable: form.state === 'Add' || form.state === 'Edit'
                }
              }
            }
          }
        }
      }
    }
  }

  Rectangle {
    id: wizardNavigationContainer
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.bottom: parent.bottom

    height: wizardNavigationLayout.childrenRect.height + form.bottomMargin + 20
    color: QfTheme.darkTheme ? QfTheme.mainBackgroundColorSemiOpaque : QfTheme.lightestGraySemiOpaque
    visible: form.model.isWizard && (tabRow.count > 1 || form.state !== 'ReadOnly')

    RowLayout {
      id: wizardNavigationLayout
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.bottom: parent.bottom
      anchors.leftMargin: 10
      anchors.rightMargin: 10
      anchors.bottomMargin: form.bottomMargin + 10
      spacing: 10

      QfButton {
        id: previousPageButton

        property bool isFirstPage: tabRow.currentIndex === 0

        Layout.preferredWidth: (parent.width - progressRing.size - 20) / 2
        visible: tabRow.count > 1
        borderColor: QfTheme.secondaryTextColor
        bgcolor: "transparent"
        color: QfTheme.mainTextColor
        text: qsTr("Previous page")
        opacity: isFirstPage ? 0.5 : 1.0

        onClicked: {
          if (!isFirstPage) {
            tabRow.currentIndex--;
          }
        }
      }

      QfProgressRing {
        id: progressRing
        Layout.preferredWidth: size
        Layout.preferredHeight: size
        Layout.alignment: Qt.AlignVCenter
        visible: tabRow.count > 1
        value: tabRow.currentIndex > 0 ? tabRow.currentIndex / (tabRow.count - 1) : 0.0
        size: 24
        color: {
          if (form.state !== 'ReadOnly') {
            if (nextPageButton.isLastPage) {
              return nextPageButton.bgcolor;
            }
            if (tabRow.currentItem) {
              if (!tabRow.currentItem.constraintHardValid) {
                return QfTheme.errorColor;
              } else if (!tabRow.currentItem.constraintSoftValid) {
                return QfTheme.warningColor;
              }
            }
          }
          return QfTheme.mainTextColor;
        }
        backgroundColor: Qt.hsla(color.hslHue, color.hslSaturation, color.hslLightness, 0.2)
      }

      QfButton {
        id: nextPageButton

        property bool isLastPage: tabRow.currentIndex >= (tabRow.count - 1)
        property bool isCurrentPageConstraintHardValid: !tabRow.currentItem || tabRow.currentItem.constraintHardValid

        Layout.fillWidth: tabRow.count <= 1
        Layout.preferredWidth: (parent.width - progressRing.size - 20) / 2
        borderColor: isLastPage && form.state !== 'ReadOnly' ? bgcolor : QfTheme.secondaryTextColor
        bgcolor: isLastPage && form.state !== 'ReadOnly' ? !form.model.constraintsHardValid ? QfTheme.errorColor : !form.model.constraintsSoftValid ? QfTheme.warningColor : QfTheme.mainColor : "transparent"
        color: isLastPage && form.state !== 'ReadOnly' ? QfTheme.mainOverlayColor : QfTheme.mainTextColor
        text: isLastPage && form.state !== 'ReadOnly' ? qsTr("Save") : qsTr("Next page")
        opacity: (isLastPage && form.state === 'ReadOnly') ? 0.5 : 1.0

        onClicked: {
          if (!isCurrentPageConstraintHardValid && form.state !== 'ReadOnly') {
            displayToast(qsTr('Hard constraints not satisfied'), 'error');
          } else if (isLastPage && form.state !== 'ReadOnly') {
            if (!form.model.constraintsHardValid) {
              displayToast(qsTr('Hard constraints not satisfied'), 'error');
            } else {
              form.confirm();
            }
          } else if (!isLastPage) {
            tabRow.currentIndex++;
          }
        }
      }
    }
  }

  Component {
    id: spacerContainer

    Item {
      height: childrenRect.height
      anchors {
        left: parent.left
        right: parent.right
        leftMargin: 12
        rightMargin: 12
      }

      Item {
        width: parent.width
        height: 36

        Rectangle {
          anchors.centerIn: parent
          width: parent.width * 0.66
          height: 3
          radius: 1
          color: QfTheme.controlBackgroundAlternateColor
          visible: containerName !== ""
        }
      }
    }
  }

  Component {
    id: textContainer

    Item {
      height: childrenRect.height
      anchors {
        left: parent.left
        right: parent.right
        leftMargin: 12
        rightMargin: 12
      }

      Label {
        id: textLabel
        width: parent.width
        height: containerName !== '' ? undefined : topPadding + bottomPadding
        text: containerName
        wrapMode: Text.WordWrap
        font.pointSize: QfTheme.tinyFont.pointSize
        font.bold: true
        topPadding: 10
        bottomPadding: 5
        color: labelOverrideColor !== undefined && labelOverrideColor ? labelColor : QfTheme.mainTextColor
      }

      Text {
        id: textContent
        text: containerCode
        wrapMode: Text.WordWrap
        font: QfTheme.defaultFont
        anchors {
          left: parent.left
          right: parent.right
          top: textLabel.bottom
        }
        bottomPadding: 10
        opacity: textLabel.opacity
        color: QfTheme.mainTextColor
        linkColor: QfTheme.mainColor
        onLinkActivated: link => {
          Qt.openUrlExternally(link);
        }
      }
    }
  }

  Component {
    id: qmlContainer

    Item {
      property QfExpressionEvaluator expression: QfExpressionEvaluator {
        attributeFormModel: form.model

        feature: form.model.featureModel.feature
        onFeatureChanged: {
          expressionChanged();
        }
      }

      height: childrenRect.height
      anchors {
        left: parent.left
        right: parent.right
        leftMargin: 12
      }

      Label {
        id: qmlLabel
        width: parent.width
        height: containerName !== '' ? undefined : topPadding + bottomPadding
        text: containerName
        wrapMode: Text.WordWrap
        font.pointSize: QfTheme.tinyFont.pointSize
        font.bold: true
        topPadding: 10
        bottomPadding: 5
        color: labelOverrideColor !== undefined && labelOverrideColor ? labelColor : QfTheme.mainTextColor
      }

      Item {
        id: qmlItem

        property string code: containerCode
        property var obj: undefined

        onCodeChanged: {
          if (obj !== undefined) {
            obj.destroy();
          }
          obj = Qt.createQmlObject(code, qmlItem, 'qmlContent');
        }

        height: childrenRect.height
        anchors {
          left: parent.left
          rightMargin: 12
          right: parent.right
          top: qmlLabel.bottom
        }
      }
    }
  }

  Component {
    id: htmlContainer

    Item {
      property string htmlCode: containerCode
      property var htmlItem: undefined

      height: childrenRect.height
      anchors {
        left: parent.left
        right: parent.right
        leftMargin: 12
      }

      Label {
        id: htmlLabel
        width: parent.width
        height: containerName !== '' ? undefined : topPadding + bottomPadding
        text: containerName
        wrapMode: Text.WordWrap
        font.pointSize: QfTheme.tinyFont.pointSize
        font.bold: true
        topPadding: 10
        bottomPadding: 5
        color: labelOverrideColor !== undefined && labelOverrideColor ? labelColor : QfTheme.mainTextColor
      }

      Item {
        id: htmlContent
        height: childrenRect.height
        anchors {
          left: parent.left
          rightMargin: 12
          right: parent.right
          top: htmlLabel.bottom
        }
      }

      onHtmlCodeChanged: {
        if (htmlItem === undefined) {
          htmlItem = Qt.createQmlObject('import QtWebView;
            WebView {
              id: htmlItem;
              height: 0;
              opacity: 0;
              anchors { top: parent.top; left: parent.left; right: parent.right; }
              onLoadingChanged: {
                if (!loading) {
                  runJavaScript("document.body.offsetHeight", function(result) {
                    anchors.left = parent.left;
                    width = parent.width;
                    height = (result + 18);
                    opacity = 1.0;
                  });
                }
              }
            }', htmlContent);
        }
        htmlItem.loadHtml(htmlCode);
      }
    }
  }

  Component {
    id: innerContainer

    Item {
      height: childrenRect.height
      anchors {
        left: parent.left
        right: parent.right
      }

      Flow {
        id: innerContainerContent
        anchors {
          left: parent.left
          right: parent.right
        }

        Repeater {
          model: QfSubModel {
            id: innerSubModel
            model: form.model
            rootIndex: form.model.mapFromSource(containerGroupIndex)
          }
          delegate: fieldItem
        }

        Connections {
          target: form.model

          function onModelReset() {
            if (containerGroupIndex !== undefined && innerContainer.visible) {
              innerSubModel.rootIndex = form.model.mapFromSource(containerGroupIndex);
            }
          }
        }
      }
    }
  }

  DelegateChooser {
    id: fieldItem
    role: "Type"

    DelegateChoice {
      roleValue: "field"
      delegate: editorItem
    }
    DelegateChoice {
      roleValue: "relation"
      delegate: editorItem
    }
    DelegateChoice {
      roleValue: "container"
      delegate: containerItem
    }
    DelegateChoice {
      roleValue: "qml"
      delegate: widgetItem
    }
    DelegateChoice {
      roleValue: "html"
      delegate: widgetItem
    }
    DelegateChoice {
      roleValue: "text"
      delegate: widgetItem
    }
    DelegateChoice {
      roleValue: "spacer"
      delegate: widgetItem
    }
  }

  Component {
    id: dummyContainer

    Item {}
  }

  /**
   * A QML/HTML/text/spacer widget
   */
  Component {
    id: widgetItem

    Item {
      width: parent && parent.width > 0 ? parent.width / ColumnCount > 190 ? parent.width / ColumnCount : parent.width : form.width
      height: widgetLoader.height

      Loader {
        id: widgetLoader

        property string containerName: Name || ''
        property string containerCode: EditorWidgetCode || ''
        property var labelOverrideColor: LabelOverrideColor
        property var labelColor: LabelColor
        property string itemType: Type

        active: form.model.featureModel.modelMode !== QfFeatureModel.MultiFeatureModel
        height: status == Loader.Ready ? item.childrenRect.height : 0
        anchors {
          left: parent.left
          right: parent.right
        }

        sourceComponent: {
          if (Type === 'qml') {
            return qmlContainer;
          } else if (Type === 'html') {
            return htmlContainer;
          } else if (Type === 'text') {
            return textContainer;
          } else if (Type === 'spacer') {
            return spacerContainer;
          }
          return dummyContainer;
        }
      }
    }
  }

  /**
   * A container
   */
  Component {
    id: containerItem

    Item {
      width: parent && parent.width > 0 ? parent.width / ColumnCount > 190 ? parent.width / ColumnCount : parent.width : form.width
      height: fieldGroupTitle.height + containerLoader.height

      Rectangle {
        id: fieldGroupBackground

        anchors.fill: parent
        visible: GroupColor ? true : false
        color: GroupColor ? Qt.hsla(GroupColor.hslHue, GroupColor.hslSaturation, GroupColor.hslLightness, 0.05) : "transparent"
      }

      Rectangle {
        id: fieldGroupTitle

        width: parent.width
        height: GroupName !== '' ? childrenRect.height : 0
        color: GroupColor ? Qt.hsla(GroupColor.hslHue, GroupColor.hslSaturation, GroupColor.hslLightness, 0.5) : QfTheme.controlBorderColor

        Rectangle {
          width: 5
          height: parent.height
          anchors.top: parent.top
          anchors.left: parent.left
          color: GroupColor ? GroupColor : "transparent"
        }

        Text {
          leftPadding: 10
          rightPadding: 10
          topPadding: 5
          bottomPadding: 5
          width: parent.width
          font.pointSize: QfTheme.tipFont.pointSize
          font.bold: true
          color: QfTheme.mainTextColor
          text: GroupName || ''
          wrapMode: Text.WordWrap
        }
      }

      Loader {
        id: containerLoader

        property var containerGroupIndex: GroupIndex
        property var labelOverrideColor: LabelOverrideColor
        property var labelColor: LabelColor
        property string itemType: Type

        active: GroupIndex !== undefined && GroupIndex.valid
        height: status == Loader.Ready ? item.childrenRect.height : 0
        anchors {
          left: parent.left
          right: parent.right
          top: fieldGroupTitle.bottom
        }

        sourceComponent: innerContainer
      }
    }
  }

  /**
   * A field editor
   */
  Component {
    id: editorItem

    Item {
      width: parent && parent.width > 0 ? parent.width / ColumnCount > 190 ? parent.width / ColumnCount : parent.width : form.width
      height: fieldContainer.height

      Item {
        id: fieldContainer

        property bool isVisible: (Type === 'field' && EditorWidget !== "Hidden") || Type === 'relation'

        visible: isVisible
        height: isVisible ? childrenRect.height : 0
        anchors {
          left: parent.left
          right: parent.right
          leftMargin: 12
        }

        Label {
          id: fieldLabel
          width: parent.width
          height: Name !== '' ? undefined : topPadding + bottomPadding
          text: Name || ''
          wrapMode: Text.WordWrap
          font.family: LabelOverrideFont ? LabelFont.family : QfTheme.tinyFont.family
          font.pointSize: QfTheme.tinyFont.pointSize
          font.bold: LabelOverrideFont ? LabelFont.bold : true
          font.italic: LabelOverrideFont ? LabelFont.italic : false
          font.underline: LabelOverrideFont ? LabelFont.underline : false
          font.strikeout: LabelOverrideFont ? LabelFont.strikeout : false
          topPadding: 10
          bottomPadding: 5
          opacity: !AttributeEditable && form.state === "Edit" ? (LabelOverrideColor ? 0.5 : 1.0) : 1.0
          color: LabelOverrideColor ? LabelColor : (!AttributeEditable && form.state !== "ReadOnly" ? QfTheme.mainTextDisabledColor : QfTheme.mainTextColor)
        }

        Label {
          id: constraintDescriptionLabel
          anchors {
            left: parent.left
            right: parent.right
            top: fieldLabel.bottom
            rightMargin: 10
          }

          font.pointSize: fieldLabel.font.pointSize * 0.8
          text: {
            if (ConstraintHardValid && ConstraintSoftValid)
              return '';
            return ConstraintDescription || '';
          }
          height: !ConstraintHardValid || !ConstraintSoftValid ? undefined : 0
          visible: !ConstraintHardValid || !ConstraintSoftValid
          opacity: fieldLabel.opacity
          color: !ConstraintHardValid ? QfTheme.errorColor : QfTheme.warningColor
          wrapMode: Text.WordWrap
        }

        Item {
          id: placeholder
          height: attributeEditorLoader.childrenRect.height
          anchors {
            left: parent.left
            right: fieldMenuButton.left
            top: constraintDescriptionLabel.bottom
            rightMargin: fieldMenuButton.visible ? 5 : 0
          }

          Loader {
            id: attributeEditorLoader
            objectName: "attributeEditorLoader" + Name

            anchors {
              left: parent.left
              right: parent.right
            }

            //disable widget if it's:
            // - not activated in multi edit mode
            // - not set to editable in the widget configuration
            // - not in edit mode (ReadOnly)
            // - a relation in multi edit mode
            property bool isAdding: form.state === 'Add'
            property bool isEditing: form.state !== 'ReadOnly'
            property bool isEnabled: !!AttributeEditable && form.state !== 'ReadOnly' && !(Type === 'relation' && form.model.featureModel.modelMode == QfFeatureModel.MultiFeatureModel)
            property bool isEditable: !!AttributeEditable && !(Type === 'relation' && form.model.featureModel.modelMode == QfFeatureModel.MultiFeatureModel)

            property var value: AttributeValue
            property var config: (EditorWidgetConfig || {})
            property var widget: EditorWidget
            property var relationEditorWidget: RelationEditorWidget
            property var relationEditorWidgetConfig: RelationEditorWidgetConfig
            property var field: Field
            property var fieldLabel: Name
            property var relationId: RelationId
            property var nmRelationId: NmRelationId
            property var constraintHardValid: ConstraintHardValid
            property var constraintSoftValid: ConstraintSoftValid
            property bool constraintsHardValid: form.model.constraintsHardValid
            property bool constraintsSoftValid: form.model.constraintsSoftValid
            property var currentFeature: form.model.featureModel.feature
            property var currentLayer: form.model.featureModel.currentLayer
            property bool autoSave: qfieldSettings.autoSave

            active: widget !== undefined && widget !== "Hidden"
            source: {
              if (widget === 'RelationEditor') {
                return 'editorwidgets/relationeditors/' + (RelationEditorWidget || 'relation_editor') + '.qml';
              }
              return 'editorwidgets/QfEditorWidget' + (widget || 'TextEdit') + '.qml';
            }

            onLoaded: {
              item.isLoaded = true;
            }

            onStatusChanged: {
              if (attributeEditorLoader.status === Loader.Error) {
                source = (widget === 'RelationEditor') ? 'editorwidgets/relationeditors/relation_editor.qml' : 'editorwidgets/QfEditorWidgetTextEdit.qml';
              }
            }
          }

          Connections {
            target: attributeEditorLoader.item

            function onValueChangeRequested(value, isNull) {
              //do not compare AttributeValue and value with strict comparison operators
              if ((AttributeValue != value || (AttributeValue !== undefined && isNull)) && !(AttributeValue === undefined && isNull)) {
                let oldValue = AttributeValue;
                AttributeValue = isNull ? undefined : value;
                valueChanged(Field, oldValue, AttributeValue);
                if (!AttributeAllowEdit && form.model.featureModel.modelMode == QfFeatureModel.MultiFeatureModel) {
                  AttributeAllowEdit = true;
                }
                // aosenuma: solo con el formulario a la vista. Al preparar la ventana de un registro de una tabla de
                // detalle (individuos, cuadrantes, cobertura), un widget llena su valor antes de que se abra; con el
                // guardado automático eso creaba un registro vacío y sin parcela, y al abrirse la ventana el
                // formulario lo olvidaba y creaba otro (5 filas así en matamoros_sa1 el 7 y 8 dic).
                if (qfieldSettings.autoSave && !setupOnly && !master.ignoreChanges && form.visible) {
                  // indirect action, no need to check for success and display a toast, the log is enough
                  save();
                }
              }
            }
            function onRequestGeometry(item, layer) {
              form.digitizingToolbar.geometryRequested = true;
              form.digitizingToolbar.geometryRequestedItem = item;
              form.digitizingToolbar.geometryRequestedLayer = layer;
            }

            function onRequestBarcode(item) {
              form.codeReader.barcodeRequestedItem = item;
              form.codeReader.open();
            }

            function onRequestJumpToPoint(center, scale, handleMargins) {
              form.requestJumpToPoint(center, scale, handleMargins);
            }
          }
        }

        QfToolButton {
          id: fieldMenuButton
          anchors {
            right: rememberButton.left
            top: constraintDescriptionLabel.bottom
            rightMargin: 5
          }

          visible: attributeEditorLoader.isEnabled && attributeEditorLoader.item && attributeEditorLoader.item.hasMenu
          enabled: visible
          width: visible ? QfTheme.toolButtonSize : 0

          iconSource: QfTheme.getThemeVectorIcon("ic_dot_menu_black_24dp")
          iconColor: QfTheme.mainTextColor
          bgcolor: "transparent"

          onClicked: {
            attributeEditorLoader.item.menu.popup(fieldMenuButton.x, fieldMenuButton.y);
          }
        }

        QfToolButton {
          id: rememberButton
          visible: !!CanRememberValue && form.state === "Add" && EditorWidget !== "Hidden" && EditorWidget !== 'RelationEditor'
          width: visible ? QfTheme.toolButtonSize : 0

          iconSource: QfTheme.getThemeVectorIcon("ic_pin_black_24dp")
          iconColor: RememberValue ? QfTheme.mainColor : QfTheme.mainTextColor
          bgcolor: "transparent"

          anchors {
            right: parent.right
            top: constraintDescriptionLabel.bottom
            verticalCenter: fieldMenuButton.verticalCenter
            rightMargin: visible ? 15 : 10
          }

          onClicked: {
            RememberValue = !RememberValue;
            if (RememberValue) {
              displayToast(qsTr("The last entered value for this field will be remembered and reused when creating new features"));
            } else {
              displayToast(qsTr("The last entered value for this field will not be reused when creating new features"));
            }
            projectInfo.saveLayerRememberedFields(form.model.featureModel.currentLayer);
          }
        }

        Label {
          id: multiEditAttributeLabel
          text: (AttributeAllowEdit ? qsTr("Value applied") : qsTr("Value skipped")) + qsTr(" (click to toggle)")
          visible: form.model.featureModel.modelMode == QfFeatureModel.MultiFeatureModel && Type !== 'relation'
          height: form.model.featureModel.modelMode == QfFeatureModel.MultiFeatureModel ? undefined : 0
          bottomPadding: form.model.featureModel.modelMode == QfFeatureModel.MultiFeatureModel ? 15 : 0
          anchors {
            left: parent.left
            top: placeholder.bottom
            rightMargin: 10
          }
          font: QfTheme.tipFont
          color: AttributeAllowEdit ? QfTheme.mainColor : QfTheme.secondaryTextColor

          MouseArea {
            anchors.fill: parent
            onClicked: {
              AttributeAllowEdit = !AttributeAllowEdit;
            }
          }
        }
      }
    }
  }

  function confirm() {
    if (form.state === "ReadOnly") {
      return;
    }

    //if this is not handled before (e.g. when this is called because the drawer is closed by tipping on the map)
    if (!model.constraintsHardValid) {
      // aosenuma: con el guardado automático, un registro nuevo ya guardado no se borra al cerrar el formulario con
      // una regla obligatoria sin cumplir: se queda como estaba en su último guardado.
      if (qfieldSettings.autoSave && form.state === 'Add' && featureCreated && !setupOnly) {
        displayToast(qsTr("El registro quedó guardado sin el último cambio: no cumple una regla obligatoria del formulario"), 'warning');
        state = 'Edit';
        featureCreated = false;
        confirmed();
        return;
      }
      displayToast(qsTr('Hard constraints not satisfied'), 'error');
      cancel();
      return;
    } else if (!model.constraintsSoftValid) {
      displayToast(qsTr('Soft constraints were not satisified'));
    }
    parent.focus = true;
    if (setupOnly) {
      temporaryStored();
      return;
    }
    // aosenuma: el registro se guarda aunque falte una pregunta de campo obligatoria (no se pierde nada); se avisa.
    const faltanAlCerrar = preguntasCampo.faltantes();
    if (faltanAlCerrar.length > 0) {
      displayToast(qsTr("Se guardó, pero falta responder: %1").arg(faltanAlCerrar.join(", ")), 'warning');
    }
    if (!save()) {
      featureCreated = false;
      return;
    }
    state = 'Edit';
    featureCreated = false;
    confirmed();
  }

  function save() {
    if (!model.constraintsHardValid) {
      return false;
    }
    // aosenuma: las preguntas de campo obligatorias ya no detienen el guardado: con el guardado automático, el
    // registro tiene que guardarse desde su primer dato. La palomita no cierra el formulario mientras falten.
    corregirCreadoSinRegistro();
    aboutToSave();
    master.ignoreChanges = true;
    let isSuccess = false;
    let errorPushed = false;
    const creando = form.state === 'Add' && !featureCreated;
    if (form.state === 'Add' && !featureCreated) {
      if (!model.featureModel.featureAdditionLocked) {
        isSuccess = model.create();
        featureCreated = isSuccess;
        if (isSuccess) {
          created();
        }
      } else {
        isSuccess = false;
        errorPushed = true;
        displayToast(qsTr('Feature addition disabled'), 'warning');
      }
    } else {
      isSuccess = model.save();
      if (isSuccess) {
        saved();
      }
    }
    master.ignoreChanges = false;
    if (!isSuccess && !errorPushed) {
      displayToast(qsTr('Unable to save changes'), 'error');
    }
    // aosenuma: un registro nuevo lleva la ubicación del teléfono, aunque nadie haya encendido el geoetiquetado.
    // aosenuma: lo contestado en las preguntas de campo se guarda si el registro existe, aunque el guardado del registro
    // mismo haya fallado (las respuestas van en otra tabla y no deben perderse por eso).
    const registroExiste = isSuccess || form.state === 'Edit' || (form.state === 'Add' && featureCreated);
    if (isSuccess && creando) {
      registroCreado();
    } else if (registroExiste && !preguntasCampo.persistir()) {
      displayToast(qsTr("El registro se guardó, pero no las preguntas ni las notas de campo"), 'error');
    }
    return isSuccess;
  }

  /**
   * aosenuma: lo agregado en campo para el registro abierto (ver QfPreguntasCampo). Se carga al cambiar de registro,
   * no al cambiar un valor, para no perder lo contestado antes de guardar.
   */
  QtObject {
    id: preguntasCampo

    property bool disponible: false
    property var lista: []
    property var respuestas: ({})
    property var notasGuardadas: []
    property var notasNuevas: []
    property var ubicacionesGuardadas: []
    property var ubicacionesNuevas: []
    property string registro: ''
    property string capa: ''
    // Sube cada vez que cambia un dato del registro, para que los cálculos de las preguntas se actualicen.
    property int revisionDatos: 0
    readonly property string usuario: cloudConnection && cloudConnection.username ? cloudConnection.username : ''

    function capaActual() {
      return form.model && form.model.featureModel ? form.model.featureModel.currentLayer : null;
    }

    function cargar(siempre) {
      const capaAbierta = capaActual();
      const listo = !!qgisProject && !!capaAbierta && QfPreguntasCampo.disponible(qgisProject, capaAbierta);
      const clave = listo ? QfPreguntasCampo.claveDeCapa(capaAbierta) : '';
      const nuevo = listo ? QfPreguntasCampo.registroDe(capaAbierta, form.model.featureModel.feature) : '';
      if (!siempre && listo === disponible && clave === capa && nuevo === registro)
        return;
      disponible = listo;
      capa = clave;
      registro = nuevo;
      if (!listo) {
        lista = [];
        respuestas = {};
        notasGuardadas = [];
        notasNuevas = [];
        ubicacionesGuardadas = [];
        ubicacionesNuevas = [];
        return;
      }
      lista = QfPreguntasCampo.preguntas(qgisProject, capaAbierta, usuario);
      const guardado = QfPreguntasCampo.guardado(qgisProject, registro);
      respuestas = Object.assign({}, guardado.respuestas);
      notasGuardadas = guardado.notas;
      notasNuevas = [];
      ubicacionesGuardadas = guardado.ubicaciones;
      ubicacionesNuevas = [];
      if (form.state === 'Add')
        encenderPosicionamiento(qsTr("Se encendió la ubicación (GPS): el registro y las fotos la necesitan"));
    }

    // La posición se lee de los objetos de la ventana principal; un formulario abierto fuera de ella no la tiene.
    function posicionamientoEncendido() {
      return typeof positionSource !== 'undefined' && !!positionSource && positionSource.active;
    }

    function encenderPosicionamiento(aviso) {
      if (typeof positioningSettings === 'undefined' || !positioningSettings || positioningSettings.positioningActivated)
        return false;
      positioningSettings.positioningActivated = true;
      displayToast(aviso);
      return true;
    }

    // La ubicación actual del teléfono para guardarla ({valor, hora, pregunta}), o null si no hay señal.
    function ubicacionActual(marcada) {
      if (!posicionamientoEncendido())
        return null;
      const u = QfPreguntasCampo.ubicacion(positionSource.positionInformation, marcada);
      return u && u.valor ? u : null;
    }

    // Botón «Ubicación»: queda pendiente y se guarda con el registro, como una nota.
    function marcarUbicacion() {
      if (encenderPosicionamiento(qsTr("Se encendió la ubicación: espera la señal y vuelve a tocar «Ubicación del teléfono»")))
        return false;
      const u = ubicacionActual(true);
      if (!u) {
        displayToast(qsTr("Todavía no hay señal de GPS: espera unos segundos, de preferencia al aire libre"), 'warning');
        return false;
      }
      ubicacionesNuevas = ubicacionesNuevas.concat([u]);
      return true;
    }

    function quitarUbicacion(i) {
      const n = ubicacionesNuevas.slice();
      n.splice(i, 1);
      ubicacionesNuevas = n;
    }

    // Al crear el registro: su ubicación automática. FALSE si no hay señal (el registro se guarda igual).
    function ubicacionAlCrear() {
      if (!disponible || QfPreguntasCampo.registroDe(capaActual(), form.model.featureModel.feature) === '')
        return false;
      const u = ubicacionActual(false);
      if (!u)
        return false;
      ubicacionesNuevas = ubicacionesNuevas.concat([u]);
      return true;
    }

    function responder(id, valor) {
      anotar(id, valor);
      alMomento();
    }

    // Lo contestado sin guardarlo todavía (mientras se escribe): se guarda con el registro o con responder().
    function anotar(id, valor) {
      if ((respuestas[id] || '') === valor && (id in respuestas))
        return;
      const r = Object.assign({}, respuestas);
      r[id] = valor;
      respuestas = r;
    }

    function agregarNota(texto) {
      notasNuevas = notasNuevas.concat([texto]);
      alMomento();
    }

    // Con el guardado automático, lo agregado en campo también se guarda al momento si el registro ya existe. Si aún no
    // existe, se guarda junto con él (ver registroCreado).
    function alMomento() {
      if (!disponible || !qfieldSettings.autoSave || form.setupOnly)
        return;
      if (form.state === 'Edit' || (form.state === 'Add' && form.featureCreated)) {
        if (!persistir())
          displayToast(qsTr("No se pudieron guardar las preguntas ni las notas de campo"), 'error');
      }
    }

    // Un dato del registro abierto (p. ej. el diámetro normal, para el diámetro equivalente).
    function valorDelRegistro(campo) {
      if (!campo || !form.model || !form.model.featureModel || !form.model.featureModel.currentLayer)
        return undefined;
      if (form.model.featureModel.currentLayer.fields.names.indexOf(campo) < 0)
        return undefined;
      return form.model.attribute(campo);
    }

    function quitarNota(i) {
      const n = notasNuevas.slice();
      n.splice(i, 1);
      notasNuevas = n;
    }

    function crear(etiqueta, opciones, obligatoria, alcance) {
      const capaAbierta = capaActual();
      const id = QfPreguntasCampo.crearPregunta(qgisProject, capaAbierta, etiqueta, opciones, obligatoria, alcance, usuario);
      if (id === '')
        return false;
      lista = QfPreguntasCampo.preguntas(qgisProject, capaAbierta, usuario);
      return true;
    }

    function crearNumeros(etiqueta, numeros, obligatoria, alcance) {
      const capaAbierta = capaActual();
      const id = QfPreguntasCampo.crearPreguntaDeNumeros(qgisProject, capaAbierta, etiqueta, numeros, obligatoria, alcance, usuario);
      if (id === '')
        return false;
      lista = QfPreguntasCampo.preguntas(qgisProject, capaAbierta, usuario);
      return true;
    }

    // Después de guardar: lo guardado sin rehacer la sección si nada cambió (no se pierde lo que se está escribiendo).
    function refrescar() {
      const capaAbierta = capaActual();
      const nuevaLista = QfPreguntasCampo.preguntas(qgisProject, capaAbierta, usuario);
      if (JSON.stringify(nuevaLista) !== JSON.stringify(lista))
        lista = nuevaLista;
      const guardado = QfPreguntasCampo.guardado(qgisProject, registro);
      const nuevas = Object.assign({}, respuestas, guardado.respuestas);
      for (const k of Object.keys(nuevas)) {
        if (!(k in guardado.respuestas))
          delete nuevas[k];
      }
      if (JSON.stringify(nuevas) !== JSON.stringify(respuestas))
        respuestas = nuevas;
      if (JSON.stringify(guardado.notas) !== JSON.stringify(notasGuardadas))
        notasGuardadas = guardado.notas;
      if (notasNuevas.length > 0)
        notasNuevas = [];
      if (JSON.stringify(guardado.ubicaciones) !== JSON.stringify(ubicacionesGuardadas))
        ubicacionesGuardadas = guardado.ubicaciones;
      if (ubicacionesNuevas.length > 0)
        ubicacionesNuevas = [];
    }

    function faltantes() {
      if (!disponible)
        return [];
      return lista.filter(p => p.obligatoria && (respuestas[p.id] || '') === '').map(p => p.etiqueta);
    }

    // Registros en los que ya se recordó anotar los demás valores, para no repetirlo con cada cambio.
    property var recordados: ({})

    // Al escribir el dato del que parte una pregunta de números (el diámetro normal), una vez por registro: que hay
    // dónde anotar los demás (p. ej. los demás tallos). Igual que el complemento de la QField oficial.
    function recordarNumeros(campo, valor) {
      if (!disponible || !campo || registro === '' || recordados[registro])
        return;
      if (valor === undefined || valor === null || String(valor).trim() === '')
        return;
      for (const p of lista) {
        if (p.tipo === 'numeros' && p.numeros && p.numeros.campo_base === campo) {
          const r = Object.assign({}, recordados);
          r[registro] = true;
          recordados = r;
          const elemento = p.numeros.elemento || 'Valor';
          const cuales = elemento !== 'Valor' ? String(elemento).toLowerCase() + 's' : qsTr("valores");
          displayToast(qsTr("¿Tiene más %1? Anótalos al final del formulario, en «%2».").arg(cuales).arg(p.etiqueta));
          return;
        }
      }
    }

    function persistir() {
      if (!disponible)
        return true;
      const capaAbierta = capaActual();
      registro = QfPreguntasCampo.registroDe(capaAbierta, form.model.featureModel.feature);
      const etiquetas = {};
      const valores = {};
      for (const p of lista) {
        etiquetas[p.id] = p.etiqueta;
        if (p.id in respuestas)
          valores[p.id] = respuestas[p.id] || '';
      }
      if (registro === '')
        return Object.keys(valores).every(k => valores[k] === '') && notasNuevas.length === 0 && ubicacionesNuevas.length === 0;
      const bien = QfPreguntasCampo.guardar(qgisProject, capaAbierta, registro, valores, etiquetas, notasNuevas, ubicacionesNuevas, usuario);
      if (bien)
        refrescar();
      return bien;
    }
  }

  Connections {
    target: form.model ? form.model.featureModel : null

    function onFeatureChanged() {
      preguntasCampo.cargar(false);
    }

    function onCurrentLayerChanged() {
      preguntasCampo.cargar(false);
    }
  }

  onStateChanged: preguntasCampo.cargar(false)
  Component.onCompleted: preguntasCampo.cargar(false)
  onValueChanged: (field, oldValue, newValue) => {
    preguntasCampo.revisionDatos++;
    preguntasCampo.recordarNumeros(field ? String(field.name) : '', newValue);
  }

  /**
   * aosenuma: coordenadas del GPS en el propio registro (gnss_lat, gnss_lon, precision_m, altitud_m y
   * precision_vertical_m). El proyecto las toma de la lectura del GPS al crear el registro; si en ese momento todavía
   * no había señal quedan vacías, y aquí se llenan en cuanto la hay: solo en un registro nuevo abierto, solo si latitud
   * y longitud siguen vacías y con una lectura de máximo 30 s. Nunca pisa un valor que ya tiene. En las capas sin
   * latitud ni longitud propias (puntos de apoyo, registro ocasional, incidente) llena precisión y altitud si la
   * precisión sigue vacía.
   */
  QtObject {
    id: coordenadasGps

    readonly property int lecturaFresca: 30 * 1000

    // Un NULL de un campo numérico llega a JavaScript como 0: latitud, longitud y precisión vacías parecían llenas y
    // nunca se completaban (probado en el Pixel el 9 dic). Una expresión sobre lo que se está editando sí lo distingue.
    property QfExpressionEvaluator evaluador: QfExpressionEvaluator {
      attributeFormModel: form.model
    }

    function vacio(v) {
      return v === undefined || v === null || v === "" || (typeof v === "number" && isNaN(v));
    }

    function vacioEnFormulario(campo) {
      const v = form.model.attribute(campo);
      if (vacio(v))
        return true;
      if (v !== 0)
        return false;
      // evaluate() devuelve texto (y QGIS da 1/0 en las comparaciones): se pide una palabra.
      return evaluador.evaluate('if("' + campo.replace(/"/g, '""') + '" IS NULL, \'nulo\', \'\')') === "nulo";
    }

    function llenar() {
      if (form.state !== 'Add' || form.setupOnly || !form.model || !form.model.featureModel)
        return;
      const capa = form.model.featureModel.currentLayer;
      const nombres = capa && capa.fields ? capa.fields.names : null;
      if (!nombres)
        return;
      const conCoordenadas = nombres.indexOf("gnss_lat") >= 0 && nombres.indexOf("gnss_lon") >= 0;
      // Lo que, vacío, dice que el registro se creó sin señal: latitud y longitud, o la precisión donde no las hay.
      const testigos = conCoordenadas ? ["gnss_lat", "gnss_lon"] : ["precision_m"];
      if (testigos.some(campo => nombres.indexOf(campo) < 0))
        return;
      if (testigos.some(campo => !vacioEnFormulario(campo)))
        return;
      if (typeof positionSource === 'undefined' || !positionSource || !positionSource.active)
        return;
      const pi = positionSource.positionInformation;
      if (!pi || !pi.latitudeValid || !pi.longitudeValid || !isFinite(pi.latitude) || !isFinite(pi.longitude))
        return;
      const t = pi.utcDateTime;
      if (t && !isNaN(t.getTime()) && Date.now() - t.getTime() > lecturaFresca)
        return;
      const valores = conCoordenadas ? [["gnss_lat", Math.round(pi.latitude * 1e6) / 1e6], ["gnss_lon", Math.round(pi.longitude * 1e6) / 1e6]] : [];
      if (pi.haccValid && isFinite(pi.hacc))
        valores.push(["precision_m", Math.round(pi.hacc * 10) / 10]);
      if (pi.elevationValid && isFinite(pi.elevation))
        valores.push(["altitud_m", Math.round(pi.elevation * 100) / 100]);
      if (pi.vaccValid && isFinite(pi.vacc))
        valores.push(["precision_vertical_m", Math.round(pi.vacc * 10) / 10]);
      let llenos = 0;
      for (const [campo, valor] of valores) {
        if (nombres.indexOf(campo) >= 0 && vacioEnFormulario(campo) && form.model.changeAttribute(campo, valor))
          llenos++;
      }
      if (llenos === 0)
        return;
      // Igual que al cambiar un dato con el guardado automático: se guarda en el momento.
      if (qfieldSettings.autoSave)
        form.save();
      displayToast((conCoordenadas ? qsTr("Se llenaron las coordenadas del GPS") : qsTr("Se llenó la precisión del GPS")) + (pi.haccValid && isFinite(pi.hacc) ? " (±" + Math.round(pi.hacc) + " m)" : "") + ".");
    }
  }

  Timer {
    interval: 2000
    repeat: true
    running: form.visible && form.state === 'Add' && !form.setupOnly
    onTriggered: {
      try {
        coordenadasGps.llenar();
      } catch (e) {
        console.warn("aosenuma: no se pudieron llenar las coordenadas del GPS: " + e);
      }
    }
  }

  function cancel() {
    if (form.state === 'Add' && featureCreated) {
      // indirect action, no need to check for success and display a toast, the log is enough
      borrarRegistroCreado();
    }

    form.state = 'ReadOnly';

    cancelled();
    featureCreated = false;
  }

  Connections {
    target: Qt.inputMethod

    function onVisibleChanged() {
      Qt.inputMethod.commit();
    }
  }

  /** The title toolbar **/
  header: ToolBar {
    id: toolbar

    topPadding: 0
    leftPadding: 0
    rightPadding: 0
    bottomPadding: 0

    height: visible ? form.topMargin + QfTheme.toolButtonSize + 10 : 0
    visible: form.state === 'Add'
    objectName: "toolbar"
    background: Rectangle {
      color: "transparent"
    }

    Rectangle {
      width: parent.width * 0.3
      height: 5
      radius: 10

      anchors.horizontalCenter: parent.horizontalCenter
      anchors.top: parent.top
      anchors.topMargin: form.topMargin + 6

      color: QfTheme.controlBorderColor
      visible: isDraggable
    }

    RowLayout {
      anchors.fill: parent
      anchors.topMargin: form.topMargin + 10
      anchors.leftMargin: form.leftMargin
      anchors.rightMargin: form.rightMargin

      QfToolButton {
        id: saveButton

        property bool isVisible: !form.model.isWizard && (form.state === 'Add' || form.state === 'Edit')

        Layout.alignment: Qt.AlignTop | Qt.AlignLeft
        visible: isVisible
        width: QfTheme.toolButtonSize
        height: QfTheme.toolButtonSize
        clip: true

        iconSource: QfTheme.getThemeVectorIcon("ic_check_white_24dp")
        iconColor: (form.state === 'Add' && model.featureModel.featureAdditionLocked) || !model.constraintsHardValid ? QfTheme.mainOverlayColor : QfTheme.mainTextColor
        bgcolor: (form.state === 'Add' && model.featureModel.featureAdditionLocked) || !model.constraintsHardValid ? QfTheme.errorColor : !model.constraintsSoftValid ? QfTheme.warningColor : model.hasConstraints ? QfTheme.goodColor : "transparent"
        borderColor: QfTheme.mainBackgroundColor
        roundborder: true
        round: true

        onClicked: {
          // aosenuma: con una pregunta de campo obligatoria sin contestar, la palomita guarda lo capturado pero no
          // cierra el formulario, y lleva a la pregunta (al final de la última pestaña).
          const faltan = setupOnly ? [] : preguntasCampo.faltantes();
          if (faltan.length > 0 && model.constraintsHardValid) {
            if (qfieldSettings.autoSave)
              save();
            displayToast(qsTr("Falta responder: %1").arg(faltan.join(", ")), 'error');
            tabRow.currentIndex = Math.max(0, tabRow.count - 1);
            return;
          }
          if (model.constraintsHardValid) {
            if (!model.constraintsSoftValid) {
              displayToast(qsTr('Soft constraints were not satisified'));
            }
            confirm();
          } else {
            displayToast(qsTr('Hard constraints not satisfied'), 'error');
          }
        }
      }

      Text {
        id: titleLabel

        Layout.fillWidth: true
        Layout.preferredHeight: parent.height
        Layout.leftMargin: (!saveButton.isVisible ? QfTheme.toolButtonSize : 0) + (!setupOnly && form.model.hasRemembrance ? QfTheme.toolButtonSize : 0)
        objectName: "titleLabel"

        font: QfTheme.strongFont
        color: QfTheme.mainTextColor

        text: {
          const featureModel = model.featureModel;
          var currentLayer = featureModel ? featureModel.currentLayer : null;
          var layerName = 'N/A';
          if (currentLayer !== null)
            layerName = currentLayer.name;
          if (form.state === 'Add')
            qsTr('Add feature on %1').arg(layerName);
          else if (form.state === 'Edit')
            qsTr('Edit feature on %1').arg(layerName);
          else
            qsTr('View feature on %1').arg(layerName);
        }

        fontSizeMode: Text.Fit
        wrapMode: Text.Wrap
        elide: Label.ElideRight
        horizontalAlignment: Qt.AlignHCenter
        verticalAlignment: Qt.AlignVCenter

        DragHandler {
          enabled: true
          target: null
          acceptedButtons: Qt.LeftButton
          grabPermissions: PointerHandler.CanTakeOverFromAnything
          dragThreshold: 5

          property var oldPos

          onActiveChanged: {
            if (active) {
              form.toolbarDragAcquired();
              oldPos = centroid.scenePosition;
            } else {
              form.toolbarDragReleased();
            }
          }

          onCentroidChanged: {
            if (active) {
              var dx = centroid.scenePosition.x - oldPos.x;
              var dy = centroid.scenePosition.y - oldPos.y;
              if (dx !== 0 || dy !== 0) {
                form.toolbarDragged(dx, dy);
                oldPos = centroid.scenePosition;
              }
            }
          }
        }
      }

      QfToolButton {
        id: closeButton

        Layout.alignment: Qt.AlignTop | Qt.AlignRight
        width: QfTheme.toolButtonSize
        height: QfTheme.toolButtonSize
        clip: true

        iconSource: !setupOnly && form.state === 'Add' ? QfTheme.getThemeVectorIcon('ic_delete_forever_white_24dp') : QfTheme.getThemeVectorIcon('ic_close_white_24dp')
        iconColor: QfTheme.mainTextColor

        onClicked: {
          Qt.inputMethod.hide();
          if ((form.state === 'Add' || form.state === 'Edit')) {
            form.requestCancel();
          } else {
            cancel();
          }
        }
      }

      QfToolButton {
        id: featureFormMenuButton

        property bool isVisible: !setupOnly && form.model.hasRemembrance && form.state === 'Add'

        Layout.alignment: Qt.AlignTop | Qt.AlignRight

        width: QfTheme.toolButtonSize
        height: QfTheme.toolButtonSize
        clip: true
        visible: isVisible

        iconSource: QfTheme.getThemeVectorIcon("ic_dot_menu_black_24dp")
        iconColor: QfTheme.mainTextColor

        onClicked: {
          featureFormMenu.popup(featureFormMenuButton.x + featureFormMenuButton.width - featureFormMenuButton.width, featureFormMenuButton.y);
        }
      }
    }
  }

  QfMenu {
    id: featureFormMenu
    objectName: "featureFormMenu"

    title: qsTr("Feature Form Menu")

    topMargin: mainWindow.sceneTopMargin
    bottomMargin: mainWindow.sceneBottomMargin

    MenuItem {
      text: qsTr('Remember All Reusable Values')

      font: QfTheme.defaultFont
      height: 48
      leftPadding: QfTheme.menuItemCheckLeftPadding

      onTriggered: form.model.activateAllRememberValues()
    }

    MenuItem {
      text: qsTr('Forget All Reusable Values')

      font: QfTheme.defaultFont
      height: 48
      leftPadding: QfTheme.menuItemCheckLeftPadding

      onTriggered: form.model.deactivateAllRememberValues()
    }
  }

  // aosenuma: borrar un registro nuevo pide confirmación (con el guardado automático ya está guardado en el teléfono).
  QfDialog {
    id: borrarNuevoDialog
    parent: mainWindow.contentItem
    z: 10000
    width: Math.min(mainWindow.width - 40, 460)
    title: qsTr("¿Borrar este registro nuevo?")
    standardButtons: Dialog.Yes | Dialog.No
    Label {
      width: parent.width
      wrapMode: Text.WordWrap
      font: QfTheme.defaultFont
      color: QfTheme.mainTextColor
      text: qsTr("Todo lo capturado en este registro se borra del teléfono y no se puede recuperar.\n\nPara guardarlo y cerrar el formulario, toca la palomita ✓.")
    }
    onAccepted: {
      if (form.state === 'Add')
        form.cancel();
    }
  }

  QfDialog {
    id: cancelDialog
    parent: mainWindow.contentItem
    z: 10000 // 1000s are embedded feature forms, user a higher value to insure the dialog will always show above embedded feature forms
    title: qsTr("Cancel")
    Label {
      width: parent.width
      wrapMode: Text.WordWrap
      text: {
        if (setupOnly) {
          return qsTr("You are about to cancel the feature setup, proceed?");
        } else if (form.state === 'Add') {
          return qsTr("You are about to dismiss the new feature, proceed?");
        }
        return qsTr("You are about to leave editing state, any changes will be lost. Proceed?");
      }
    }
    onAccepted: {
      form.cancel();
    }
  }
}
