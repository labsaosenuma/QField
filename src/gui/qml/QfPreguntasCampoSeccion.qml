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
 * Una pregunta se contesta eligiendo de una lista o, si es de números, escribiendo uno o varios valores, un renglón
 * por valor («Tallo 2 … cm», «+ Agregar tallo»). La respuesta de números se guarda con punto decimal y separada por
 * «; » (p. ej. «12.5; 8; 7»), igual que el complemento de la QField oficial.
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
      id: preguntaDelegado
      width: seccion.ancho
      spacing: 2

      required property var modelData
      readonly property bool esNumeros: modelData.tipo === 'numeros'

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
        visible: !preguntaDelegado.esNumeros
        enabled: seccion.editable
        model: preguntaDelegado.esNumeros ? [] : [qsTr("(sin respuesta)")].concat(modelData.opciones)
        currentIndex: {
          const valor = estado.respuestas[modelData.id] || '';
          const i = modelData.opciones.indexOf(valor);
          return i < 0 ? 0 : i + 1;
        }
        onActivated: index => {
          estado.responder(modelData.id, index <= 0 ? '' : modelData.opciones[index - 1]);
        }
      }

      Loader {
        width: parent.width
        active: preguntaDelegado.esNumeros
        sourceComponent: CampoDeNumeros {
          pregunta: preguntaDelegado.modelData
          estado: seccion.estado
          editable: seccion.editable
        }
      }
    }
  }

  /**
   * Una pregunta de números: un renglón por valor («Tallo 2 [   ] cm  ✕») y abajo «+ Agregar tallo». Lo escrito se
   * anota al momento y se guarda al terminar de escribir cada valor. Un valor fuera de rango se marca en rojo, pero se
   * guarda igual (como las reglas suaves del formulario).
   */
  component CampoDeNumeros: Column {
    id: campo

    required property var pregunta
    required property var estado
    property bool editable: false

    readonly property var config: pregunta && pregunta.numeros ? pregunta.numeros : ({})
    readonly property string unidad: config.unidad || ''
    readonly property string elemento: config.elemento || qsTr("Valor")
    readonly property int desde: config.desde !== undefined ? config.desde : 1
    readonly property bool conMinimo: typeof config.minimo === 'number'
    readonly property bool conMaximo: typeof config.maximo === 'number'
    readonly property string rango: {
      const u = unidad !== '' ? ' ' + unidad : '';
      if (conMinimo && conMaximo)
        return qsTr("%1–%2%3").arg(config.minimo).arg(config.maximo).arg(u);
      if (conMinimo)
        return qsTr("mínimo %1%2").arg(config.minimo).arg(u);
      if (conMaximo)
        return qsTr("máximo %1%2").arg(config.maximo).arg(u);
      return '';
    }

    // Los renglones con que se arma la lista; lo escrito después se lee de las casillas. `revision` sube con cada cambio.
    property var textos: ['']
    property int revision: 0
    property bool enfocarUltimo: false

    readonly property var validos: {
      revision;
      return textosActuales().map(t => numero(t)).filter(n => isFinite(n));
    }

    spacing: 4

    // Un número escrito por la persona, con coma o punto decimal; NaN si no es un número.
    function numero(texto) {
      if (typeof texto === 'number')
        return texto;
      const t = String(texto === undefined || texto === null ? '' : texto).trim().replace(',', '.');
      if (!/^[-+]?(\d+\.?\d*|\.\d+)$/.test(t))
        return NaN;
      return Number(t);
    }

    function textosActuales() {
      const t = [];
      for (let i = 0; i < renglones.count; i++) {
        const r = renglones.itemAt(i);
        t.push(r ? r.texto : '');
      }
      return t;
    }

    function valorGuardable() {
      return textosActuales().map(t => numero(t)).filter(n => isFinite(n)).map(n => String(n)).join('; ');
    }

    // Lo escrito se anota al momento y se guarda poco después de dejar de escribir, por el mismo camino que una
    // respuesta de lista (responder). No se espera a «terminar de editar»: en Android esa señal no siempre llega (al
    // tocar «+ Agregar» la lista se rehace y la casilla desaparece sin avisar), y lo escrito no se guardaba.
    function anotar() {
      revision++;
      estado.anotar(pregunta.id, valorGuardable());
      guardarPronto.restart();
    }

    function guardar() {
      guardarPronto.stop();
      revision++;
      estado.responder(pregunta.id, valorGuardable());
    }

    function agregar() {
      guardar();
      enfocarUltimo = true;
      textos = textosActuales().concat(['']);
      revision++;
    }

    Timer {
      id: guardarPronto
      interval: 1200
      repeat: false
      onTriggered: campo.guardar()
    }

    Component.onDestruction: {
      if (guardarPronto.running) {
        try {
          estado.responder(pregunta.id, valorGuardable());
        } catch (e) {
          console.warn("aosenuma: no se pudo guardar la respuesta de números al cerrar: " + e);
        }
      }
    }

    function quitar(i) {
      const t = textosActuales();
      t.splice(i, 1);
      textos = t.length > 0 ? t : [''];
      guardar();
    }

    Component.onCompleted: {
      const guardado = String(estado.respuestas[pregunta.id] || '');
      const partes = guardado.split(';').map(t => t.trim()).filter(t => t !== '');
      textos = partes.length > 0 ? partes : [''];
      revision++;
    }

    Label {
      width: parent.width
      visible: !!campo.config.ayuda
      text: campo.config.ayuda || ''
      font: QfTheme.tipFont
      color: QfTheme.secondaryTextColor
      wrapMode: Text.WordWrap
    }

    Label {
      width: parent.width
      visible: !campo.editable && campo.validos.length === 0
      text: qsTr("(sin respuesta)")
      font: QfTheme.defaultFont
      color: QfTheme.secondaryTextColor
    }

    Repeater {
      id: renglones
      model: campo.textos

      delegate: Column {
        id: renglon
        width: campo.width
        visible: campo.editable || isFinite(valor)

        required property var modelData
        required property int index

        readonly property string texto: casilla.text
        readonly property real valor: campo.numero(casilla.text)
        readonly property bool noEsNumero: casilla.text.trim() !== '' && !isFinite(valor)
        readonly property bool fueraDeRango: isFinite(valor) && ((campo.conMinimo && valor < campo.config.minimo) || (campo.conMaximo && valor > campo.config.maximo))

        function enfocar() {
          casilla.forceActiveFocus();
        }

        RowLayout {
          width: parent.width
          spacing: 6

          Label {
            Layout.preferredWidth: Math.max(implicitWidth, 72)
            text: campo.elemento + " " + (campo.desde + renglon.index)
            font: QfTheme.defaultFont
            color: QfTheme.mainTextColor
          }

          QfTextField {
            id: casilla
            Layout.fillWidth: true
            enabled: campo.editable
            text: renglon.modelData
            suffixText: campo.unidad
            inputMethodHints: Qt.ImhFormattedNumbersOnly
            placeholderText: qsTr("Escribe el número")
            color: renglon.fueraDeRango || renglon.noEsNumero ? QfTheme.errorColor : QfTheme.mainTextColor
            onTextEdited: campo.anotar()
            onEditingFinished: campo.guardar()
          }

          QfToolButton {
            visible: campo.editable
            iconSource: QfTheme.getThemeVectorIcon('ic_close_white_24dp')
            iconColor: QfTheme.mainTextColor
            bgcolor: "transparent"
            onClicked: campo.quitar(renglon.index)
          }
        }

        Label {
          width: parent.width
          visible: renglon.fueraDeRango || renglon.noEsNumero
          text: renglon.noEsNumero ? qsTr("Escribe solo el número, por ejemplo 12.5") : qsTr("Fuera de rango (%1)").arg(campo.rango)
          font: QfTheme.tipFont
          color: QfTheme.errorColor
          wrapMode: Text.WordWrap
        }
      }

      onItemAdded: (index, item) => {
        if (campo.enfocarUltimo && index === campo.textos.length - 1) {
          campo.enfocarUltimo = false;
          item.enfocar();
        }
      }
    }

    QfButton {
      visible: campo.editable
      width: parent.width
      text: campo.config.elemento ? qsTr("+ Agregar %1").arg(String(campo.config.elemento).toLowerCase()) : qsTr("+ Agregar otro valor")
      bgcolor: "transparent"
      color: QfTheme.mainColor
      onClicked: campo.agregar()
    }

    Label {
      id: resumen
      width: parent.width
      readonly property bool calcula: campo.config.calculo === 'diametro_equivalente' && !!campo.config.campo_base
      readonly property real base: {
        campo.estado.revisionDatos;
        return calcula ? campo.numero(campo.estado.valorDelRegistro(campo.config.campo_base)) : NaN;
      }
      readonly property string unidadBase: campo.unidad !== '' ? campo.unidad : "cm"
      visible: calcula && (isFinite(base) || campo.validos.length > 0)
      text: {
        if (!isFinite(base))
          return qsTr("Escribe el diámetro normal del formulario para calcular el diámetro equivalente.");
        const tallos = 1 + campo.validos.length;
        const suma = campo.validos.reduce((s, d) => s + d * d, base * base);
        const equivalente = (Math.round(Math.sqrt(suma) * 10) / 10).toFixed(1);
        return qsTr("Con el diámetro normal (%1 %2): %3 · diámetro equivalente %4 %2").arg(base).arg(unidadBase).arg(tallos === 1 ? qsTr("1 tallo") : qsTr("%1 tallos").arg(tallos)).arg(equivalente);
      }
      font: QfTheme.tipFont
      color: isFinite(base) ? QfTheme.mainColor : QfTheme.secondaryTextColor
      wrapMode: Text.WordWrap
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
        tipoLista.checked = true;
        unidadNumeros.text = '';
        elementoNumeros.text = '';
        minimoNumeros.text = '';
        maximoNumeros.text = '';
        ayudaNumeros.text = '';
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

    // Con todos los campos de una pregunta de números no cabe en un teléfono chico con el teclado abierto: se desplaza.
    Flickable {
      width: parent.width
      implicitWidth: contenidoPregunta.implicitWidth
      implicitHeight: Math.min(contenidoPregunta.implicitHeight, dialogoPregunta.parent ? dialogoPregunta.parent.height * 0.55 : 420)
      height: implicitHeight
      contentWidth: width
      contentHeight: contenidoPregunta.implicitHeight
      clip: true
      boundsBehavior: Flickable.StopAtBounds

      Column {
        id: contenidoPregunta
        width: parent.width
        spacing: 10

        QfTextField {
          id: textoPregunta
          width: parent.width
          placeholderText: qsTr("¿Qué quieres preguntar?")
        }

        Label {
          width: parent.width
          text: qsTr("Tipo de respuesta")
          font: QfTheme.tipFont
          color: QfTheme.secondaryTextColor
          wrapMode: Text.WordWrap
        }

        // En su propia columna: los botones de opción solo se excluyen entre hermanos.
        Column {
          width: parent.width

          RadioButton {
            id: tipoLista
            width: parent.width
            text: qsTr("Elegir de una lista")
            font: QfTheme.defaultFont
            checked: true
          }
          RadioButton {
            id: tipoNumeros
            width: parent.width
            text: qsTr("Números (uno o varios)")
            font: QfTheme.defaultFont
          }
        }

        Column {
          width: parent.width
          spacing: 10
          visible: tipoLista.checked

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
        }

        Column {
          width: parent.width
          spacing: 6
          visible: tipoNumeros.checked

          Label {
            width: parent.width
            text: qsTr("Se contesta escribiendo uno o varios números, uno por renglón.")
            font: QfTheme.tipFont
            color: QfTheme.secondaryTextColor
            wrapMode: Text.WordWrap
          }

          QfTextField {
            id: unidadNumeros
            width: parent.width
            placeholderText: qsTr("Unidad (por ejemplo: cm, m, %)")
          }

          QfTextField {
            id: elementoNumeros
            width: parent.width
            placeholderText: qsTr("¿Cómo se llama cada valor? (por ejemplo: Tallo)")
          }

          RowLayout {
            width: parent.width
            spacing: 10

            QfTextField {
              id: minimoNumeros
              Layout.fillWidth: true
              inputMethodHints: Qt.ImhFormattedNumbersOnly
              placeholderText: qsTr("Mínimo (opcional)")
            }
            QfTextField {
              id: maximoNumeros
              Layout.fillWidth: true
              inputMethodHints: Qt.ImhFormattedNumbersOnly
              placeholderText: qsTr("Máximo (opcional)")
            }
          }

          QfTextField {
            id: ayudaNumeros
            width: parent.width
            placeholderText: qsTr("Ayuda para quien captura (opcional)")
          }

          Label {
            width: parent.width
            readonly property string elemento: elementoNumeros.text.trim() !== '' ? elementoNumeros.text.trim() : qsTr("Valor")
            text: qsTr("Así se verá: «%1 1 ___ %2» y el botón «+ Agregar %3» para escribir más.").arg(elemento).arg(unidadNumeros.text.trim()).arg(elementoNumeros.text.trim() !== '' ? elementoNumeros.text.trim().toLowerCase() : qsTr("otro valor"))
            font: QfTheme.tipFont
            color: QfTheme.secondaryTextColor
            wrapMode: Text.WordWrap
          }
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
        Column {
          width: parent.width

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
        }
        Label {
          width: parent.width
          text: paraTodos.checked ? qsTr("A los demás les llega cuando sincronizan.") : qsTr("Solo aparece en tus formularios.")
          font: QfTheme.tipFont
          color: QfTheme.secondaryTextColor
          wrapMode: Text.WordWrap
        }
      }
    }

    // Un número escrito en el diálogo: vacío es «sin límite»; NaN si no es un número.
    function limite(texto) {
      const t = texto.trim().replace(',', '.');
      if (t === '')
        return undefined;
      return /^[-+]?(\d+\.?\d*|\.\d+)$/.test(t) ? Number(t) : NaN;
    }

    // Si falta algo, se avisa y el diálogo se vuelve a abrir con lo que ya se escribió.
    function reabrir(aviso) {
      displayToast(aviso, 'warning');
      Qt.callLater(dialogoPregunta.open);
    }

    onAccepted: {
      const etiqueta = textoPregunta.text.trim();
      const alcance = soloYo.checked ? 'propio' : 'todos';
      if (etiqueta === '') {
        reabrir(qsTr("Escribe la pregunta"));
        return;
      }
      let bien = false;
      if (tipoNumeros.checked) {
        const minimo = limite(minimoNumeros.text);
        const maximo = limite(maximoNumeros.text);
        if (Number.isNaN(minimo) || Number.isNaN(maximo)) {
          reabrir(qsTr("El mínimo y el máximo van solo con números, por ejemplo 0.5"));
          return;
        }
        if (minimo !== undefined && maximo !== undefined && minimo > maximo) {
          reabrir(qsTr("El mínimo no puede ser mayor que el máximo"));
          return;
        }
        const numeros = {
          "unidad": unidadNumeros.text.trim(),
          "elemento": elementoNumeros.text.trim(),
          "ayuda": ayudaNumeros.text.trim()
        };
        if (minimo !== undefined)
          numeros.minimo = minimo;
        if (maximo !== undefined)
          numeros.maximo = maximo;
        bien = estado.crearNumeros(etiqueta, numeros, obligatoria.checked, alcance);
      } else {
        const opciones = textoOpciones.text.split('\n').map(o => o.trim()).filter(o => o !== '');
        if (opciones.length === 0) {
          reabrir(qsTr("Escribe al menos una opción, una por renglón"));
          return;
        }
        bien = estado.crear(etiqueta, opciones, obligatoria.checked, alcance);
      }
      if (!bien) {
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
