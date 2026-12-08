/***************************************************************************
                        qfpreguntascampo.cpp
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

#include "qfpreguntascampo.h"

#include <QDateTime>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QUuid>
#include <algorithm>
#include <cmath>
#include <qgsexpression.h>
#include <qgsfeatureiterator.h>
#include <qgsfeaturerequest.h>
#include <qgsmessagelog.h>
#include <qgsproject.h>
#include <qgsvariantutils.h>
#include <qgsvectorlayer.h>

const QString QfPreguntasCampo::CAPA_PREGUNTAS = QStringLiteral( "aosenuma_preguntas_campo" );
const QString QfPreguntasCampo::CAPA_RESPUESTAS = QStringLiteral( "aosenuma_respuestas_campo" );

namespace
{
  QgsVectorLayer *tabla( QgsProject *project, const QString &clave )
  {
    if ( !project )
      return nullptr;
    const QList<QgsMapLayer *> capas = project->mapLayers().values();
    for ( QgsMapLayer *capa : capas )
    {
      QgsVectorLayer *vl = qobject_cast<QgsVectorLayer *>( capa );
      if ( vl && vl->isValid() && QfPreguntasCampo::claveDeCapa( vl ) == clave )
        return vl;
    }
    return nullptr;
  }

  //! Un momento en la hora del teléfono con su desfase, p. ej. 2026-12-07T11:30:00-06:00.
  QString horaLocal( const QDateTime &momento )
  {
    const QDateTime local = momento.toLocalTime();
    return local.toOffsetFromUtc( local.offsetFromUtc() ).toString( Qt::ISODate );
  }

  QString ahora()
  {
    return horaLocal( QDateTime::currentDateTime() );
  }

  //! Las filas de respuestas_campo que no son respuesta a una pregunta.
  bool esNota( const QString &tipo ) { return tipo == QLatin1String( "nota" ); }
  bool esUbicacion( const QString &tipo ) { return tipo == QLatin1String( "ubicacion" ); }

  QString texto( const QgsFeature &f, const QString &campo )
  {
    const QVariant v = f.attribute( campo );
    return QgsVariantUtils::isNull( v ) ? QString() : v.toString();
  }

  bool editar( QgsVectorLayer *layer, bool &yaEditaba )
  {
    yaEditaba = layer->isEditable();
    return yaEditaba || layer->startEditing();
  }

  bool asentar( QgsVectorLayer *layer, bool yaEditaba )
  {
    if ( yaEditaba )
      return true;
    if ( layer->commitChanges() )
      return true;
    QgsMessageLog::logMessage( QObject::tr( "Preguntas de campo: no se pudo guardar en %1: %2" ).arg( layer->name(), layer->commitErrors().join( QStringLiteral( "; " ) ) ), QStringLiteral( "QField" ), Qgis::Warning );
    layer->rollBack();
    return false;
  }

  //! La configuración de una pregunta de números, o vacío si \a guardadas no es una.
  QVariantMap numerosDe( const QString &guardadas )
  {
    const QJsonDocument json = QJsonDocument::fromJson( guardadas.toUtf8() );
    if ( !json.isObject() || json.object().value( QStringLiteral( "tipo" ) ).toString() != QLatin1String( "numeros" ) )
      return QVariantMap();
    const QJsonObject o = json.object();
    QVariantMap salida;
    for ( const QString &clave : { QStringLiteral( "unidad" ), QStringLiteral( "elemento" ), QStringLiteral( "ayuda" ), QStringLiteral( "calculo" ), QStringLiteral( "campo_base" ) } )
    {
      const QString valor = o.value( clave ).toString().trimmed();
      if ( !valor.isEmpty() )
        salida[clave] = valor;
    }
    for ( const QString &clave : { QStringLiteral( "desde" ), QStringLiteral( "minimo" ), QStringLiteral( "maximo" ) } )
    {
      const QJsonValue v = o.value( clave );
      bool esNumero = v.isDouble();
      double numero = v.toDouble();
      if ( v.isString() )
        numero = v.toString().trimmed().replace( ',', '.' ).toDouble( &esNumero );
      if ( esNumero && std::isfinite( numero ) )
        salida[clave] = numero;
    }
    if ( !salida.contains( QStringLiteral( "elemento" ) ) )
      salida[QStringLiteral( "elemento" )] = QStringLiteral( "Valor" );
    if ( !salida.contains( QStringLiteral( "desde" ) ) )
      salida[QStringLiteral( "desde" )] = 1;
    else
      salida[QStringLiteral( "desde" )] = static_cast<int>( std::lround( salida[QStringLiteral( "desde" )].toDouble() ) );
    return salida;
  }

  QStringList opcionesDe( const QString &guardadas )
  {
    QStringList salida;
    const QJsonDocument json = QJsonDocument::fromJson( guardadas.toUtf8() );
    if ( json.isObject() )
      return salida;
    if ( json.isArray() )
    {
      for ( const QJsonValue &v : json.array() )
        if ( !v.toString().trimmed().isEmpty() )
          salida << v.toString().trimmed();
      return salida;
    }
    for ( const QString &linea : guardadas.split( '\n' ) )
      if ( !linea.trimmed().isEmpty() )
        salida << linea.trimmed();
    return salida;
  }
} // namespace

QfPreguntasCampo::QfPreguntasCampo( QObject *parent )
  : QObject( parent )
{
}

QString QfPreguntasCampo::claveDeCapa( QgsVectorLayer *layer )
{
  if ( !layer )
    return QString();
  const QString remota = layer->customProperty( QStringLiteral( "QFieldSync/remoteLayerId" ) ).toString();
  return remota.isEmpty() ? layer->id() : remota;
}

bool QfPreguntasCampo::disponible( QgsProject *project, QgsVectorLayer *layer )
{
  if ( !project || !layer || layer->fields().indexOf( QStringLiteral( "uuid" ) ) < 0 )
    return false;
  const QString clave = claveDeCapa( layer );
  if ( clave == CAPA_PREGUNTAS || clave == CAPA_RESPUESTAS )
    return false;
  return tabla( project, CAPA_PREGUNTAS ) && tabla( project, CAPA_RESPUESTAS );
}

QString QfPreguntasCampo::registroDe( QgsVectorLayer *layer, const QgsFeature &feature )
{
  if ( !layer )
    return QString();
  const int indice = layer->fields().indexOf( QStringLiteral( "uuid" ) );
  if ( indice < 0 || indice >= feature.attributeCount() )
    return QString();
  const QVariant v = feature.attribute( indice );
  return QgsVariantUtils::isNull( v ) ? QString() : v.toString();
}

QVariantList QfPreguntasCampo::preguntas( QgsProject *project, QgsVectorLayer *layer, const QString &usuario )
{
  QVariantList salida;
  QgsVectorLayer *capa = tabla( project, CAPA_PREGUNTAS );
  if ( !capa || !layer )
    return salida;

  QList<QgsFeature> encontradas;
  QgsFeatureRequest pedido( QgsExpression( QgsExpression::createFieldEqualityExpression( QStringLiteral( "capa_id" ), claveDeCapa( layer ) ) ) );
  QgsFeatureIterator it = capa->getFeatures( pedido );
  QgsFeature f;
  while ( it.nextFeature( f ) )
  {
    const QVariant activa = f.attribute( QStringLiteral( "activa" ) );
    if ( !QgsVariantUtils::isNull( activa ) && !activa.toBool() )
      continue;
    const QString alcance = texto( f, QStringLiteral( "alcance" ) );
    if ( alcance == QLatin1String( "propio" ) && texto( f, QStringLiteral( "creada_por" ) ) != usuario )
      continue;
    if ( texto( f, QStringLiteral( "etiqueta" ) ).trimmed().isEmpty() )
      continue;
    encontradas << f;
  }
  std::sort( encontradas.begin(), encontradas.end(), []( const QgsFeature &a, const QgsFeature &b ) {
    const QString ha = texto( a, QStringLiteral( "creada_en" ) ), hb = texto( b, QStringLiteral( "creada_en" ) );
    return ha == hb ? a.id() < b.id() : ha < hb;
  } );

  for ( const QgsFeature &p : std::as_const( encontradas ) )
  {
    QVariantMap pregunta;
    pregunta[QStringLiteral( "id" )] = texto( p, QStringLiteral( "uuid" ) );
    pregunta[QStringLiteral( "etiqueta" )] = texto( p, QStringLiteral( "etiqueta" ) ).trimmed();
    const QString opciones = texto( p, QStringLiteral( "opciones" ) );
    const QVariantMap numeros = numerosDe( opciones );
    pregunta[QStringLiteral( "tipo" )] = numeros.isEmpty() ? QStringLiteral( "lista" ) : QStringLiteral( "numeros" );
    pregunta[QStringLiteral( "opciones" )] = numeros.isEmpty() ? opcionesDe( opciones ) : QStringList();
    pregunta[QStringLiteral( "numeros" )] = numeros;
    pregunta[QStringLiteral( "obligatoria" )] = p.attribute( QStringLiteral( "obligatoria" ) ).toBool();
    pregunta[QStringLiteral( "alcance" )] = texto( p, QStringLiteral( "alcance" ) );
    pregunta[QStringLiteral( "creada_por" )] = texto( p, QStringLiteral( "creada_por" ) );
    salida << pregunta;
  }
  return salida;
}

QVariantMap QfPreguntasCampo::guardado( QgsProject *project, const QString &registro )
{
  QVariantMap respuestas;
  QVariantList notas;
  QVariantList ubicaciones;
  QgsVectorLayer *capa = tabla( project, CAPA_RESPUESTAS );
  if ( capa && !registro.isEmpty() )
  {
    QList<QgsFeature> filas;
    QgsFeatureIterator it = capa->getFeatures( QgsFeatureRequest( QgsExpression( QgsExpression::createFieldEqualityExpression( QStringLiteral( "id_registro" ), registro ) ) ) );
    QgsFeature f;
    while ( it.nextFeature( f ) )
      filas << f;
    // En orden de captura: si dos teléfonos contestaron la misma pregunta, queda la última respuesta.
    std::sort( filas.begin(), filas.end(), []( const QgsFeature &a, const QgsFeature &b ) {
      const QString ha = texto( a, QStringLiteral( "capturado_en" ) ), hb = texto( b, QStringLiteral( "capturado_en" ) );
      return ha == hb ? a.id() < b.id() : ha < hb;
    } );
    for ( const QgsFeature &fila : std::as_const( filas ) )
    {
      const QString tipo = texto( fila, QStringLiteral( "tipo" ) );
      if ( esUbicacion( tipo ) )
      {
        QVariantMap lugar;
        lugar[QStringLiteral( "valor" )] = texto( fila, QStringLiteral( "valor" ) );
        lugar[QStringLiteral( "pregunta" )] = texto( fila, QStringLiteral( "pregunta" ) );
        lugar[QStringLiteral( "autor" )] = texto( fila, QStringLiteral( "capturado_por" ) );
        lugar[QStringLiteral( "hora" )] = texto( fila, QStringLiteral( "capturado_en" ) );
        if ( !lugar[QStringLiteral( "valor" )].toString().trimmed().isEmpty() )
          ubicaciones << lugar;
      }
      else if ( esNota( tipo ) )
      {
        QVariantMap nota;
        nota[QStringLiteral( "texto" )] = texto( fila, QStringLiteral( "valor" ) );
        nota[QStringLiteral( "autor" )] = texto( fila, QStringLiteral( "capturado_por" ) );
        nota[QStringLiteral( "hora" )] = texto( fila, QStringLiteral( "capturado_en" ) );
        if ( !nota[QStringLiteral( "texto" )].toString().trimmed().isEmpty() )
          notas << nota;
      }
      else
      {
        respuestas[texto( fila, QStringLiteral( "id_pregunta" ) )] = texto( fila, QStringLiteral( "valor" ) );
      }
    }
  }
  QVariantMap salida;
  salida[QStringLiteral( "respuestas" )] = respuestas;
  salida[QStringLiteral( "notas" )] = notas;
  salida[QStringLiteral( "ubicaciones" )] = ubicaciones;
  return salida;
}

QVariantMap QfPreguntasCampo::ubicacion( const QfGnssPositionInformation &posicion, bool marcada )
{
  QVariantMap salida;
  if ( !posicion.latitudeValid() || !posicion.longitudeValid() )
    return salida;
  const double lat = posicion.latitude(), lon = posicion.longitude();
  if ( !std::isfinite( lat ) || !std::isfinite( lon ) || std::abs( lat ) > 90 || std::abs( lon ) > 180 || ( lat == 0 && lon == 0 ) )
    return salida;
  const QDateTime fix = posicion.utcDateTime();
  // Una posición vieja (el GPS se quedó sin señal) no dice dónde se está ahora.
  if ( fix.isValid() && std::abs( fix.secsTo( QDateTime::currentDateTimeUtc() ) ) > 600 )
    return salida;

  QString valor = QStringLiteral( "%1, %2" ).arg( QString::number( lat, 'f', 7 ), QString::number( lon, 'f', 7 ) );
  if ( posicion.haccValid() && std::isfinite( posicion.hacc() ) )
    valor += QStringLiteral( " ±%1 m" ).arg( std::lround( posicion.hacc() ) );
  salida[QStringLiteral( "valor" )] = valor;
  salida[QStringLiteral( "hora" )] = fix.isValid() ? horaLocal( fix ) : ahora();
  salida[QStringLiteral( "pregunta" )] = marcada ? QStringLiteral( "Ubicación marcada" ) : QStringLiteral( "Ubicación al crear el registro" );
  return salida;
}

namespace
{
  QString crear( QgsVectorLayer *capa, QgsVectorLayer *layer, const QString &etiqueta, const QString &opciones, bool obligatoria, const QString &alcance, const QString &usuario )
  {
    bool yaEditaba = false;
    if ( !editar( capa, yaEditaba ) )
      return QString();

    const QString id = QUuid::createUuid().toString();
    QgsFeature f( capa->fields() );
    f.setAttribute( QStringLiteral( "uuid" ), id );
    f.setAttribute( QStringLiteral( "capa_id" ), QfPreguntasCampo::claveDeCapa( layer ) );
    f.setAttribute( QStringLiteral( "capa" ), layer->name() );
    f.setAttribute( QStringLiteral( "etiqueta" ), etiqueta.trimmed() );
    f.setAttribute( QStringLiteral( "opciones" ), opciones );
    f.setAttribute( QStringLiteral( "obligatoria" ), obligatoria ? 1 : 0 );
    f.setAttribute( QStringLiteral( "alcance" ), alcance == QLatin1String( "propio" ) ? QStringLiteral( "propio" ) : QStringLiteral( "todos" ) );
    f.setAttribute( QStringLiteral( "creada_por" ), usuario );
    f.setAttribute( QStringLiteral( "creada_en" ), ahora() );
    f.setAttribute( QStringLiteral( "activa" ), 1 );
    if ( !capa->addFeature( f ) )
    {
      if ( !yaEditaba )
        capa->rollBack();
      return QString();
    }
    return asentar( capa, yaEditaba ) ? id : QString();
  }

  //! Un número escrito por la persona (acepta coma decimal), o NaN si no es un número.
  double numeroDe( const QVariant &v )
  {
    if ( QgsVariantUtils::isNull( v ) )
      return std::nan( "" );
    bool bien = false;
    const double numero = v.toString().trimmed().replace( ',', '.' ).toDouble( &bien );
    return bien && std::isfinite( numero ) ? numero : std::nan( "" );
  }
} // namespace

QString QfPreguntasCampo::crearPregunta( QgsProject *project, QgsVectorLayer *layer, const QString &etiqueta, const QStringList &opciones, bool obligatoria, const QString &alcance, const QString &usuario )
{
  QgsVectorLayer *capa = tabla( project, CAPA_PREGUNTAS );
  QStringList limpias;
  for ( const QString &o : opciones )
    if ( !o.trimmed().isEmpty() && !limpias.contains( o.trimmed() ) )
      limpias << o.trimmed();
  if ( !capa || !layer || etiqueta.trimmed().isEmpty() || limpias.isEmpty() )
    return QString();
  return crear( capa, layer, etiqueta, QString::fromUtf8( QJsonDocument( QJsonArray::fromStringList( limpias ) ).toJson( QJsonDocument::Compact ) ), obligatoria, alcance, usuario );
}

QString QfPreguntasCampo::crearPreguntaDeNumeros( QgsProject *project, QgsVectorLayer *layer, const QString &etiqueta, const QVariantMap &numeros, bool obligatoria, const QString &alcance, const QString &usuario )
{
  QgsVectorLayer *capa = tabla( project, CAPA_PREGUNTAS );
  if ( !capa || !layer || etiqueta.trimmed().isEmpty() )
    return QString();

  QJsonObject config;
  config[QStringLiteral( "tipo" )] = QStringLiteral( "numeros" );
  for ( const QString &clave : { QStringLiteral( "unidad" ), QStringLiteral( "elemento" ), QStringLiteral( "ayuda" ) } )
  {
    const QString valor = numeros.value( clave ).toString().trimmed();
    if ( !valor.isEmpty() )
      config[clave] = valor;
  }
  const double minimo = numeroDe( numeros.value( QStringLiteral( "minimo" ) ) );
  const double maximo = numeroDe( numeros.value( QStringLiteral( "maximo" ) ) );
  if ( std::isfinite( minimo ) && std::isfinite( maximo ) && minimo > maximo )
    return QString();
  if ( std::isfinite( minimo ) )
    config[QStringLiteral( "minimo" )] = minimo;
  if ( std::isfinite( maximo ) )
    config[QStringLiteral( "maximo" )] = maximo;
  return crear( capa, layer, etiqueta, QString::fromUtf8( QJsonDocument( config ).toJson( QJsonDocument::Compact ) ), obligatoria, alcance, usuario );
}

bool QfPreguntasCampo::borrarRegistro( QgsProject *project, const QString &registro )
{
  QgsVectorLayer *capa = tabla( project, CAPA_RESPUESTAS );
  if ( !capa || registro.isEmpty() )
    return false;
  QgsFeatureIds filas;
  QgsFeatureIterator it = capa->getFeatures( QgsFeatureRequest( QgsExpression( QgsExpression::createFieldEqualityExpression( QStringLiteral( "id_registro" ), registro ) ) ).setFlags( Qgis::FeatureRequestFlag::NoGeometry ) );
  QgsFeature f;
  while ( it.nextFeature( f ) )
    filas << f.id();
  if ( filas.isEmpty() )
    return true;
  bool yaEditaba = false;
  if ( !editar( capa, yaEditaba ) )
    return false;
  if ( !capa->deleteFeatures( filas ) )
  {
    if ( !yaEditaba )
      capa->rollBack();
    return false;
  }
  return asentar( capa, yaEditaba );
}

bool QfPreguntasCampo::guardar( QgsProject *project, QgsVectorLayer *layer, const QString &registro, const QVariantMap &respuestas, const QVariantMap &etiquetas, const QStringList &notas, const QVariantList &ubicaciones, const QString &usuario )
{
  QgsVectorLayer *capa = tabla( project, CAPA_RESPUESTAS );
  if ( !capa || !layer || registro.isEmpty() )
    return false;

  // Las respuestas que ya tiene el registro, por pregunta (la última si hay dos).
  QMap<QString, QgsFeature> existentes;
  {
    QList<QgsFeature> filas;
    QgsFeatureIterator it = capa->getFeatures( QgsFeatureRequest( QgsExpression( QgsExpression::createFieldEqualityExpression( QStringLiteral( "id_registro" ), registro ) ) ) );
    QgsFeature f;
    while ( it.nextFeature( f ) )
    {
      const QString tipo = texto( f, QStringLiteral( "tipo" ) );
      if ( !esNota( tipo ) && !esUbicacion( tipo ) )
        filas << f;
    }
    std::sort( filas.begin(), filas.end(), []( const QgsFeature &a, const QgsFeature &b ) {
      return texto( a, QStringLiteral( "capturado_en" ) ) < texto( b, QStringLiteral( "capturado_en" ) );
    } );
    for ( const QgsFeature &fila : std::as_const( filas ) )
      existentes[texto( fila, QStringLiteral( "id_pregunta" ) )] = fila;
  }

  QStringList notasLimpias;
  for ( const QString &n : notas )
    if ( !n.trimmed().isEmpty() )
      notasLimpias << n.trimmed();

  QList<QVariantMap> ubicacionesLimpias;
  for ( const QVariant &u : ubicaciones )
    if ( !u.toMap().value( QStringLiteral( "valor" ) ).toString().trimmed().isEmpty() )
      ubicacionesLimpias << u.toMap();

  bool hayCambios = !notasLimpias.isEmpty() || !ubicacionesLimpias.isEmpty();
  for ( auto it = respuestas.constBegin(); it != respuestas.constEnd(); ++it )
  {
    const QString valor = it.value().toString().trimmed();
    const bool existe = existentes.contains( it.key() );
    if ( ( existe && texto( existentes[it.key()], QStringLiteral( "valor" ) ) != valor ) || ( !existe && !valor.isEmpty() ) )
      hayCambios = true;
  }
  if ( !hayCambios )
    return true;

  bool yaEditaba = false;
  if ( !editar( capa, yaEditaba ) )
    return false;

  const QString hora = ahora();
  const int iValor = capa->fields().indexOf( QStringLiteral( "valor" ) );
  const int iPor = capa->fields().indexOf( QStringLiteral( "capturado_por" ) );
  const int iEn = capa->fields().indexOf( QStringLiteral( "capturado_en" ) );
  bool bien = true;

  auto nueva = [&]( const QString &tipo, const QString &idPregunta, const QString &pregunta, const QString &valor, const QString &cuando = QString() ) {
    QgsFeature f( capa->fields() );
    f.setAttribute( QStringLiteral( "uuid" ), QUuid::createUuid().toString() );
    f.setAttribute( QStringLiteral( "capa_id" ), claveDeCapa( layer ) );
    f.setAttribute( QStringLiteral( "capa" ), layer->name() );
    f.setAttribute( QStringLiteral( "id_registro" ), registro );
    if ( !idPregunta.isEmpty() )
      f.setAttribute( QStringLiteral( "id_pregunta" ), idPregunta );
    f.setAttribute( QStringLiteral( "tipo" ), tipo );
    if ( !pregunta.isEmpty() )
      f.setAttribute( QStringLiteral( "pregunta" ), pregunta );
    f.setAttribute( QStringLiteral( "valor" ), valor );
    f.setAttribute( QStringLiteral( "capturado_por" ), usuario );
    f.setAttribute( QStringLiteral( "capturado_en" ), cuando.isEmpty() ? hora : cuando );
    bien = capa->addFeature( f ) && bien;
  };

  for ( auto it = respuestas.constBegin(); it != respuestas.constEnd(); ++it )
  {
    const QString valor = it.value().toString().trimmed();
    if ( existentes.contains( it.key() ) )
    {
      const QgsFeature &fila = existentes[it.key()];
      if ( texto( fila, QStringLiteral( "valor" ) ) == valor )
        continue;
      if ( valor.isEmpty() )
      {
        bien = capa->deleteFeature( fila.id() ) && bien;
        continue;
      }
      bien = capa->changeAttributeValue( fila.id(), iValor, valor ) && bien;
      bien = capa->changeAttributeValue( fila.id(), iPor, usuario ) && bien;
      bien = capa->changeAttributeValue( fila.id(), iEn, hora ) && bien;
    }
    else if ( !valor.isEmpty() )
    {
      nueva( QStringLiteral( "respuesta" ), it.key(), etiquetas.value( it.key() ).toString(), valor );
    }
  }
  for ( const QString &nota : std::as_const( notasLimpias ) )
    nueva( QStringLiteral( "nota" ), QString(), QString(), nota );
  for ( const QVariantMap &u : std::as_const( ubicacionesLimpias ) )
    nueva( QStringLiteral( "ubicacion" ), QString(), u.value( QStringLiteral( "pregunta" ) ).toString(), u.value( QStringLiteral( "valor" ) ).toString().trimmed(), u.value( QStringLiteral( "hora" ) ).toString() );

  if ( !bien )
  {
    if ( !yaEditaba )
      capa->rollBack();
    return false;
  }
  return asentar( capa, yaEditaba );
}
