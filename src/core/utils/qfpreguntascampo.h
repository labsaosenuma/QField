/***************************************************************************
                        qfpreguntascampo.h
                        ---------------
  aosenuma: preguntas y notas que la brigada agrega en campo.
 ***************************************************************************/

/***************************************************************************
 *                                                                         *
 *   This program is free software; you can redistribute it and/or modify  *
 *   it under the terms of the GNU General Public License as published by  *
 *   the Free Software Foundation; either version 2 of the License, or     *
 *   (at your option) any later version.                                   *
 *                                                                         *
 ***************************************************************************/

#ifndef QFPREGUNTASCAMPO_H
#define QFPREGUNTASCAMPO_H

#include "qfgnsspositioninformation.h"
#include "qfield_core_export.h"

#include <QObject>
#include <QVariantList>
#include <QVariantMap>
#include <qgsfeature.h>

class QgsProject;
class QgsVectorLayer;

/**
 * aosenuma: preguntas y notas que la brigada agrega en campo, sin tocar el formulario del proyecto.
 *
 * El proyecto trae dos tablas sin geometría en «preguntas de campo.gpkg», con la subida a la nube encendida como
 * cualquier capa de captura: `preguntas_campo` (la pregunta, sus opciones, si es obligatoria y quién la ve) y
 * `respuestas_campo` (la respuesta de cada registro a cada pregunta, y las notas sueltas). Viajan por la
 * sincronización de siempre: lo que una persona agrega sube con sus registros y a las demás les llega al sincronizar.
 *
 * Cada registro se liga por su columna `uuid` y cada capa por el id que tenía en el proyecto del servidor
 * (`QFieldSync/remoteLayerId`), que no cambia al empaquetar. Si el proyecto no trae las dos tablas o la capa no tiene
 * `uuid`, el formulario no muestra nada de esto.
 *
 * \ingroup core
 */
class QFIELD_CORE_EXPORT QfPreguntasCampo : public QObject
{
    Q_OBJECT

  public:
    explicit QfPreguntasCampo( QObject *parent = nullptr );

    //! El id con que el servidor conoce a la capa: el del proyecto original, aunque el paquete le haya puesto otro.
    static Q_INVOKABLE QString claveDeCapa( QgsVectorLayer *layer );

    //! ¿El proyecto trae las dos tablas y la capa admite preguntas (tiene `uuid` y no es una de las dos tablas)?
    static Q_INVOKABLE bool disponible( QgsProject *project, QgsVectorLayer *layer );

    //! El identificador del registro (`uuid`), o vacío si la capa no lo tiene o aún no se llena.
    static Q_INVOKABLE QString registroDe( QgsVectorLayer *layer, const QgsFeature &feature );

    /**
     * Las preguntas vigentes de una capa que ve \a usuario: las de todos y las suyas. Cada una es un mapa con
     * `id`, `etiqueta`, `tipo` (`lista` o `numeros`), `opciones` (lista de textos; vacía en las de números),
     * `numeros` (en las de números: `unidad`, `elemento`, `desde`, `minimo`, `maximo`, `ayuda`, `calculo` y
     * `campo_base`, los que traiga), `obligatoria`, `alcance` (`todos` o `propio`) y `creada_por`, en el orden en que
     * se crearon.
     *
     * En la tabla, `opciones` de una pregunta de lista es una lista JSON; la de una pregunta de números es un objeto
     * JSON con `"tipo": "numeros"` y su configuración. Su respuesta son los números con punto decimal separados por
     * «; » (p. ej. «12.5; 8; 7»).
     */
    static Q_INVOKABLE QVariantList preguntas( QgsProject *project, QgsVectorLayer *layer, const QString &usuario );

    /**
     * Lo guardado para un registro: `respuestas` (mapa del id de la pregunta a su valor), `notas` (lista de mapas con
     * `texto`, `autor` y `hora`, en orden) y `ubicaciones` (lista de mapas con `valor`, `pregunta`, `autor` y `hora`).
     */
    static Q_INVOKABLE QVariantMap guardado( QgsProject *project, const QString &registro );

    /**
     * La ubicación del teléfono lista para guardarse: un mapa con `valor` («lat, lon ±precisión m», WGS84 con 7
     * decimales), `hora` (la del fix, en hora local con desfase) y `pregunta` («Ubicación marcada» si la marcó la
     * persona, «Ubicación al crear el registro» si no). Vacío si la posición no es válida o tiene más de diez minutos.
     */
    static Q_INVOKABLE QVariantMap ubicacion( const QfGnssPositionInformation &posicion, bool marcada );

    /**
     * Crea una pregunta para la capa y la guarda de una vez, para que suba aunque se cancele el formulario.
     * Devuelve su id, o vacío si no se pudo.
     */
    static Q_INVOKABLE QString crearPregunta( QgsProject *project, QgsVectorLayer *layer, const QString &etiqueta, const QStringList &opciones, bool obligatoria, const QString &alcance, const QString &usuario );

    /**
     * Como crearPregunta(), pero la respuesta son uno o varios números. \a numeros trae lo que la persona llenó:
     * `unidad`, `elemento` (cómo se llama cada valor, p. ej. «Tallo»), `minimo`, `maximo` y `ayuda`; todo opcional.
     */
    static Q_INVOKABLE QString crearPreguntaDeNumeros( QgsProject *project, QgsVectorLayer *layer, const QString &etiqueta, const QVariantMap &numeros, bool obligatoria, const QString &alcance, const QString &usuario );

    //! Borra lo agregado en campo a un registro que se borró (respuestas, notas y ubicaciones). FALSE si no se pudo.
    static Q_INVOKABLE bool borrarRegistro( QgsProject *project, const QString &registro );

    /**
     * Guarda las respuestas (id de la pregunta → valor; un valor vacío borra la respuesta) y agrega las notas y las
     * ubicaciones nuevas de un registro (cada ubicación: `valor`, `pregunta` y `hora`, como las da ubicacion()).
     * Devuelve FALSE si algo no se pudo guardar.
     */
    static Q_INVOKABLE bool guardar( QgsProject *project, QgsVectorLayer *layer, const QString &registro, const QVariantMap &respuestas, const QVariantMap &etiquetas, const QStringList &notas, const QVariantList &ubicaciones, const QString &usuario );

    //! Nombres de las dos tablas en el proyecto del servidor.
    static const QString CAPA_PREGUNTAS;
    static const QString CAPA_RESPUESTAS;
};

#endif // QFPREGUNTASCAMPO_H
