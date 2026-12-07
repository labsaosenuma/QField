import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import org.qfield.core
import org.qfield.gui

/**
 * aosenuma: al final del formulario, las preguntas que la brigada agregó en campo para esta capa, las notas y las
 * ubicaciones del teléfono guardadas con el registro, y el botón «Agregar pregunta, nota o ubicación». El estado vive en el formulario (`estado`), porque esta sección solo
 * se arma al llegar a la última pestaña y lo contestado no debe perderse ni saltarse la revisión de obligatorias.
 *
 * \ingroup qml_gui
 */
Column {
  id: seccion

  required property var estado
  property bool editable: false

  spacing: 8
  topPadding: 18
  bottomPadding: 12
  leftPadding: 12
  rightPadding: 12

  readonly property real ancho: width - leftPadding - rightPadding

  function horaCorta(texto) {
    if (!texto)
      return '';
    const t = texto.replace('T', ' ');
    return t.length >= 16 ? t.substring(0, 16) : t;
  }

  Rectangle {
    width: seccion.ancho
    height: 1
    color: QfTheme.controlBorderColor
  }

  Label {
    width: seccion.ancho
    visible: estado.lista.length > 0 || estado.notasGuardadas.length > 0 || estado.notasNuevas.length > 0 || estado.ubicacionesGuardadas.length > 0 || estado.ubicacionesNuevas.length > 0
    text: qsTr("Agregado en campo")
    font: QfTheme.strongFont
    color: QfTheme.mainColor
    wrapMode: Text.WordWrap
  }

  Repeater {
    model: estado.lista

    delegate: Column {
      width: seccion.ancho
      spacing: 2

      required property var modelData

      Label {
        width: parent.width
        text: modelData.etiqueta + (modelData.alcance === 'propio' ? qsTr(" · solo tú") : "")
        font: QfTheme.defaultFont
        color: QfTheme.mainTextColor
        wrapMode: Text.WordWrap
      }

      Label {
        visible: modelData.obligatoria
        text: qsTr("Obligatoria")
        font: QfTheme.tipFont
        color: (estado.respuestas[modelData.id] || '') === '' ? QfTheme.errorColor : QfTheme.secondaryTextColor
      }

      QfComboBox {
        width: parent.width
        enabled: seccion.editable
        model: [qsTr("(sin respuesta)")].concat(modelData.opciones)
        currentIndex: {
          const valor = estado.respuestas[modelData.id] || '';
          const i = modelData.opciones.indexOf(valor);
          return i < 0 ? 0 : i + 1;
        }
        onActivated: index => {
          estado.responder(modelData.id, index <= 0 ? '' : modelData.opciones[index - 1]);
        }
      }
    }
  }

  Repeater {
    model: estado.notasGuardadas

    delegate: Column {
      width: seccion.ancho
      spacing: 0

      required property var modelData

      Label {
        width: parent.width
        text: modelData.texto
        font: QfTheme.defaultFont
        color: QfTheme.mainTextColor
        wrapMode: Text.WordWrap
      }
      Label {
        width: parent.width
        text: qsTr("Nota de %1 · %2").arg(modelData.autor || qsTr("sin cuenta")).arg(seccion.horaCorta(modelData.hora))
        font: QfTheme.tipFont
        color: QfTheme.secondaryTextColor
        wrapMode: Text.WordWrap
      }
    }
  }

  Repeater {
    model: estado.notasNuevas

    delegate: RowLayout {
      width: seccion.ancho

      required property var modelData
      required property int index

      Label {
        Layout.fillWidth: true
        text: modelData + "  " + qsTr("(se guarda con el registro)")
        font: QfTheme.defaultFont
        color: QfTheme.mainTextColor
        wrapMode: Text.WordWrap
      }
      QfToolButton {
        iconSource: QfTheme.getThemeVectorIcon('ic_close_white_24dp')
        iconColor: QfTheme.mainTextColor
        bgcolor: "transparent"
        onClicked: estado.quitarNota(index)
      }
    }
  }

  Repeater {
    model: estado.ubicacionesGuardadas

    delegate: Column {
      width: seccion.ancho
      spacing: 0

      required property var modelData

      Label {
        width: parent.width
        text: qsTr("Ubicación del teléfono · %1").arg(modelData.valor)
        font: QfTheme.defaultFont
        color: QfTheme.mainTextColor
        wrapMode: Text.WrapAtWordBoundaryOrAnywhere
      }
      Label {
        width: parent.width
        text: [modelData.pregunta, modelData.autor, seccion.horaCorta(modelData.hora)].filter(t => !!t).join(" · ")
        font: QfTheme.tipFont
        color: QfTheme.secondaryTextColor
        wrapMode: Text.WordWrap
      }
    }
  }

  Repeater {
    model: estado.ubicacionesNuevas

    delegate: RowLayout {
      width: seccion.ancho

      required property var modelData
      required property int index

      Label {
        Layout.fillWidth: true
        text: qsTr("Ubicación del teléfono · %1").arg(modelData.valor) + "  " + qsTr("(nueva, se guarda con el registro)")
        font: QfTheme.defaultFont
        color: QfTheme.mainTextColor
        wrapMode: Text.WrapAtWordBoundaryOrAnywhere
      }
      QfToolButton {
        iconSource: QfTheme.getThemeVectorIcon('ic_close_white_24dp')
        iconColor: QfTheme.mainTextColor
        bgcolor: "transparent"
        onClicked: estado.quitarUbicacion(index)
      }
    }
  }

  QfButton {
    id: botonAgregar
    visible: seccion.editable
    width: seccion.ancho
    text: qsTr("Agregar pregunta, nota o ubicación")
    bgcolor: "transparent"
    color: QfTheme.mainColor
    borderColor: QfTheme.mainColor
    onClicked: menuAgregar.popup(botonAgregar, 0, botonAgregar.height)
  }

  QfMenu {
    id: menuAgregar
    title: qsTr("Agregar")

    MenuItem {
      text: qsTr("Pregunta nueva")
      font: QfTheme.defaultFont
      height: 48
      leftPadding: 10
      onTriggered: {
        textoPregunta.text = '';
        textoOpciones.text = '';
        obligatoria.checked = false;
        paraTodos.checked = true;
        dialogoPregunta.open();
      }
    }
    MenuItem {
      text: qsTr("Nota")
      font: QfTheme.defaultFont
      height: 48
      leftPadding: 10
      onTriggered: {
        textoNota.text = '';
        dialogoNota.open();
      }
    }
    MenuItem {
      text: qsTr("Ubicación del teléfono")
      font: QfTheme.defaultFont
      height: 48
      leftPadding: 10
      onTriggered: {
        if (estado.marcarUbicacion())
          displayToast(qsTr("Ubicación marcada: se guarda con el registro"));
      }
    }
  }

  QfDialog {
    id: dialogoPregunta
    parent: Overlay.overlay
    x: (parent.width - width) / 2
    y: Math.max(20, (parent.height - height) / 3)
    width: Math.min(parent.width - 40, 460)
    title: qsTr("Pregunta nueva")

    Column {
      width: parent.width
      spacing: 10

      QfTextField {
        id: textoPregunta
        width: parent.width
        placeholderText: qsTr("¿Qué quieres preguntar?")
      }

      Label {
        width: parent.width
        text: qsTr("Opciones de respuesta, una por renglón (por ejemplo: Sí, No, No se sabe)")
        font: QfTheme.tipFont
        color: QfTheme.secondaryTextColor
        wrapMode: Text.WordWrap
      }

      // Sin texto de ejemplo adentro: en Material el ejemplo de varios renglones se encima con lo que se escribe.
      TextArea {
        id: textoOpciones
        width: parent.width
        height: Math.max(110, contentHeight + topPadding + bottomPadding)
        wrapMode: TextEdit.Wrap
        font: QfTheme.defaultFont
      }

      QfSwitch {
        id: obligatoria
        width: parent.width
        text: qsTr("Obligatoria")
        font: QfTheme.defaultFont
        checked: false
      }

      Label {
        width: parent.width
        text: qsTr("¿Quién la ve?")
        font: QfTheme.tipFont
        color: QfTheme.secondaryTextColor
        wrapMode: Text.WordWrap
      }
      RadioButton {
        id: paraTodos
        width: parent.width
        text: qsTr("Todos, en esta capa")
        font: QfTheme.defaultFont
        checked: true
      }
      RadioButton {
        id: soloYo
        width: parent.width
        text: qsTr("Solo yo")
        font: QfTheme.defaultFont
      }
      Label {
        width: parent.width
        text: paraTodos.checked ? qsTr("A los demás les llega cuando sincronizan.") : qsTr("Solo aparece en tus formularios.")
        font: QfTheme.tipFont
        color: QfTheme.secondaryTextColor
        wrapMode: Text.WordWrap
      }
    }

    onAccepted: {
      const opciones = textoOpciones.text.split('\n').map(o => o.trim()).filter(o => o !== '');
      if (textoPregunta.text.trim() === '' || opciones.length === 0) {
        displayToast(qsTr("Escribe la pregunta y al menos una opción"), 'warning');
        return;
      }
      if (!estado.crear(textoPregunta.text.trim(), opciones, obligatoria.checked, soloYo.checked ? 'propio' : 'todos')) {
        displayToast(qsTr("No se pudo guardar la pregunta"), 'error');
      } else {
        displayToast(qsTr("Pregunta agregada"));
      }
    }
  }

  QfDialog {
    id: dialogoNota
    parent: Overlay.overlay
    x: (parent.width - width) / 2
    y: Math.max(20, (parent.height - height) / 3)
    width: Math.min(parent.width - 40, 460)
    title: qsTr("Nota")

    // Dentro de un Column: el diálogo mide su contenido por la altura implícita, y la del TextArea solo es de un renglón.
    Column {
      width: parent.width

      TextArea {
        id: textoNota
        width: parent.width
        height: Math.max(120, contentHeight + topPadding + bottomPadding)
        wrapMode: TextEdit.Wrap
        font: QfTheme.defaultFont
        placeholderText: qsTr("Escribe la nota")
      }
    }

    onAccepted: {
      if (textoNota.text.trim() !== '')
        estado.agregarNota(textoNota.text.trim());
    }
  }
}
