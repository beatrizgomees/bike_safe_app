import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

/// Um endereço encontrado na busca.
class Lugar {
  const Lugar(this.nome, this.ponto);

  final String nome;
  final LatLng ponto;
}

/// Uma rota de bicicleta devolvida pelo serviço de roteamento.
class RotaCalculada {
  RotaCalculada({required this.pontos, required this.distanciaM, required this.duracaoS});

  final List<LatLng> pontos;
  final double distanciaM;
  final double duracaoS;
}

/// Erro com mensagem pronta para mostrar ao usuário.
class ErroRota implements Exception {
  ErroRota(this.mensagem);

  final String mensagem;

  @override
  String toString() => mensagem;
}

/// Busca endereços (Nominatim) e calcula rotas de bicicleta (OSRM, perfil bike).
/// Os dois serviços são públicos e gratuitos, com limite de 1 requisição por segundo.
class RotasService {
  RotasService({http.Client? cliente}) : _http = cliente ?? http.Client();

  final http.Client _http;

  // O navegador não deixa trocar o User-Agent; no celular ele identifica o app.
  static Map<String, String> get _cabecalhos =>
      kIsWeb ? const {} : const {'User-Agent': 'BikeSafe/1.0 (projeto academico)'};

  // Recife e região metropolitana: oeste, norte, leste, sul
  static const _viewbox = '-35.05,-7.90,-34.83,-8.20';

  /// Endereços que combinam com [texto], restritos à região do Recife.
  Future<List<Lugar>> buscarLugares(String texto) async {
    final t = texto.trim();
    if (t.length < 3) return const [];

    final uri = Uri.https('nominatim.openstreetmap.org', '/search', {
      'q': t,
      'format': 'jsonv2',
      'limit': '5',
      'countrycodes': 'br',
      'viewbox': _viewbox,
      'bounded': '1',
      'accept-language': 'pt-BR',
    });

    final http.Response r;
    try {
      r = await _http.get(uri, headers: _cabecalhos).timeout(const Duration(seconds: 15));
    } catch (_) {
      throw ErroRota('Sem conexão para buscar o endereço.');
    }

    if (r.statusCode != 200) throw ErroRota('Não foi possível buscar o endereço.');

    final lista = jsonDecode(utf8.decode(r.bodyBytes)) as List;

    return [
      for (final i in lista)
        Lugar(
          i['display_name'] as String,
          LatLng(double.parse(i['lat'] as String), double.parse(i['lon'] as String)),
        ),
    ];
  }

  /// Até 3 rotas de bicicleta entre [origem] e [destino]; a primeira é a mais rápida.
  Future<List<RotaCalculada>> calcularRotas(LatLng origem, LatLng destino) async {
    // O OSRM recebe longitude,latitude
    final coords = '${origem.longitude},${origem.latitude};${destino.longitude},${destino.latitude}';
    final uri = Uri.parse('https://routing.openstreetmap.de/routed-bike/route/v1/driving/$coords'
        '?overview=full&geometries=geojson&alternatives=3');

    final http.Response r;
    try {
      r = await _http.get(uri, headers: _cabecalhos).timeout(const Duration(seconds: 20));
    } catch (_) {
      throw ErroRota('Sem conexão com o serviço de rotas.');
    }

    if (r.statusCode != 200) throw ErroRota('O serviço de rotas não respondeu. Tente de novo.');

    final dados = jsonDecode(r.body) as Map<String, dynamic>;
    final rotas = (dados['routes'] as List?) ?? const [];

    if (dados['code'] != 'Ok' || rotas.isEmpty) {
      throw ErroRota('Nenhuma rota de bicicleta encontrada entre esses pontos.');
    }

    return [
      for (final rota in rotas)
        RotaCalculada(
          pontos: [
            for (final c in rota['geometry']['coordinates'] as List)
              LatLng((c[1] as num).toDouble(), (c[0] as num).toDouble()),
          ],
          distanciaM: (rota['distance'] as num).toDouble(),
          duracaoS: (rota['duration'] as num).toDouble(),
        ),
    ];
  }
}
