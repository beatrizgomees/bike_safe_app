import 'dart:math' as math;

import 'package:bikesafe_app/models/acidente.dart';
import 'package:latlong2/latlong.dart';

import 'rotas_service.dart';

/// Distância máxima (m) para um acidente contar como "no caminho" da rota.
const raioAcidenteM = 50.0;

/// Distância máxima (m) para um trecho da rota contar como "em ciclovia/ciclofaixa".
const toleranciaCicloviaM = 15.0;

/// Resultado da análise de risco de uma rota.
class AvaliacaoRota {
  AvaliacaoRota({
    required this.rota,
    required this.acidentes,
    required this.metrosEmCiclovia,
  });

  final RotaCalculada rota;
  final List<Acidente> acidentes; // acidentes a até [raioAcidenteM] do trajeto
  final double metrosEmCiclovia;

  double get km => rota.distanciaM / 1000;
  int get minutos => (rota.duracaoS / 60).round();
  double get percCiclovia =>
      rota.distanciaM == 0 ? 0 : (100 * metrosEmCiclovia / rota.distanciaM).clamp(0, 100);
}

/// Avalia cada rota e devolve da mais segura para a menos segura:
/// menos acidentes no caminho, depois mais trechos em ciclovia, depois a mais curta.
List<AvaliacaoRota> avaliarRotas(
  List<RotaCalculada> rotas,
  List<Acidente> acidentes,
  List<List<LatLng>> linhasCiclo,
) {
  final avaliacoes = [for (final r in rotas) _avaliar(r, acidentes, linhasCiclo)];

  avaliacoes.sort((a, b) {
    final porAcidentes = a.acidentes.length.compareTo(b.acidentes.length);
    if (porAcidentes != 0) return porAcidentes;
    final porCiclovia = b.percCiclovia.compareTo(a.percCiclovia);
    if (porCiclovia != 0) return porCiclovia;
    return a.rota.distanciaM.compareTo(b.rota.distanciaM);
  });

  return avaliacoes;
}

AvaliacaoRota _avaliar(RotaCalculada rota, List<Acidente> acidentes, List<List<LatLng>> linhasCiclo) {
  final plano = _Plano(rota.pontos.first.latitude);
  final trajeto = [for (final p in rota.pontos) plano.xy(p)];
  final caixa = _Caixa.de(trajeto).ampliada(raioAcidenteM);

  // 1) Acidentes perto do trajeto
  final perto = <Acidente>[];
  for (final a in acidentes) {
    if (!a.temPosicao) continue;
    final p = plano.xy(a.ponto);
    if (!caixa.contem(p)) continue;
    if (_distanciaAteLinha(p, trajeto) <= raioAcidenteM) perto.add(a);
  }

  // 2) Metros da rota sobre ciclovia/ciclofaixa: o ponto médio de cada segmento
  //    precisa estar a até [toleranciaCicloviaM] de alguma linha cicloviária.
  final ciclo = [
    for (final linha in linhasCiclo)
      if (linha.length > 1) [for (final p in linha) plano.xy(p)],
  ].where((l) => _Caixa.de(l).ampliada(toleranciaCicloviaM).cruza(caixa)).toList();

  var metros = 0.0;
  for (var i = 0; i < trajeto.length - 1; i++) {
    final a = trajeto[i], b = trajeto[i + 1];
    final meio = math.Point((a.x + b.x) / 2, (a.y + b.y) / 2);
    if (ciclo.any((l) => _distanciaAteLinha(meio, l) <= toleranciaCicloviaM)) {
      metros += a.distanceTo(b);
    }
  }

  return AvaliacaoRota(rota: rota, acidentes: perto, metrosEmCiclovia: metros);
}

/// Converte latitude/longitude em metros num plano local.
/// Em distâncias de poucos quilômetros o erro é desprezível.
class _Plano {
  _Plano(double latRef) : _kx = 111320 * math.cos(latRef * math.pi / 180);

  final double _kx;
  static const _ky = 110540.0;

  math.Point<double> xy(LatLng p) => math.Point(p.longitude * _kx, p.latitude * _ky);
}

class _Caixa {
  _Caixa(this.minX, this.minY, this.maxX, this.maxY);

  factory _Caixa.de(List<math.Point<double>> pts) {
    var minX = double.infinity, minY = double.infinity;
    var maxX = -double.infinity, maxY = -double.infinity;
    for (final p in pts) {
      minX = math.min(minX, p.x);
      minY = math.min(minY, p.y);
      maxX = math.max(maxX, p.x);
      maxY = math.max(maxY, p.y);
    }
    return _Caixa(minX, minY, maxX, maxY);
  }

  final double minX, minY, maxX, maxY;

  _Caixa ampliada(double m) => _Caixa(minX - m, minY - m, maxX + m, maxY + m);

  bool contem(math.Point<double> p) => p.x >= minX && p.x <= maxX && p.y >= minY && p.y <= maxY;

  bool cruza(_Caixa o) => minX <= o.maxX && maxX >= o.minX && minY <= o.maxY && maxY >= o.minY;
}

double _distanciaAteLinha(math.Point<double> p, List<math.Point<double>> linha) {
  if (linha.length == 1) return p.distanceTo(linha.first);
  var menor = double.infinity;
  for (var i = 0; i < linha.length - 1; i++) {
    menor = math.min(menor, _distanciaAteSegmento(p, linha[i], linha[i + 1]));
  }
  return menor;
}

double _distanciaAteSegmento(math.Point<double> p, math.Point<double> a, math.Point<double> b) {
  final dx = b.x - a.x, dy = b.y - a.y;
  final l2 = dx * dx + dy * dy;
  final t = l2 == 0 ? 0.0 : (((p.x - a.x) * dx + (p.y - a.y) * dy) / l2).clamp(0.0, 1.0);
  return p.distanceTo(math.Point(a.x + t * dx, a.y + t * dy));
}
