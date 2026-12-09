import 'dart:async';

import 'package:bikesafe_app/components/detalhe.dart';
import 'package:bikesafe_app/dashboard_controller.dart';
import 'package:bikesafe_app/location/location_service.dart';
import 'package:bikesafe_app/models/acidente.dart';
import 'package:bikesafe_app/risco_rota.dart';
import 'package:bikesafe_app/rotas_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

// Mesmas cores do mapa
const _corAcidente = Color(0xFFC2410C);
const _corRotaSegura = Color(0xFF15803D); // verde
const _corOrigem = Color(0xFF15803D);
const _corDestino = Color(0xFFB91C1C);

/// Aba de rotas: o ciclista escolhe origem e destino, o app traça até 3 rotas de
/// bicicleta e indica a mais segura (menos acidentes no caminho e mais ciclovia).
class RotasTela extends StatefulWidget {
  const RotasTela(this.c, {super.key});

  final DashboardController c;

  @override
  State<RotasTela> createState() => _RotasTelaState();
}

enum _Campo { origem, destino }

class _RotasTelaState extends State<RotasTela> {
  final _servico = RotasService();
  final _mapa = MapController();
  final _textoOrigem = TextEditingController();
  final _textoDestino = TextEditingController();

  Lugar? _origem; // null = minha localização
  Lugar? _destino;

  _Campo? _buscandoEm;
  List<Lugar> _sugestoes = const [];
  bool _buscandoSugestoes = false;
  Timer? _espera;   // espera o usuário parar de digitar antes de buscar
  int _pedido = 0;  // descarta respostas de buscas antigas

  bool _carregando = false;
  String? _erro;

  List<AvaliacaoRota> _avaliacoes = const [];
  int _escolhida = 0;
  Acidente? _acidenteAberto;

  DashboardController get c => widget.c;

  @override
  void dispose() {
    _espera?.cancel();
    _textoOrigem.dispose();
    _textoDestino.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------------ busca

  /// Autocomplete: chamado a cada letra digitada. Espera 600 ms sem digitação
  /// antes de buscar, para respeitar o limite de 1 requisição por segundo do Nominatim.
  void _aoDigitar(_Campo campo, String texto) {
    _espera?.cancel();

    // O texto mudou: o lugar escolhido antes deixa de valer
    if (campo == _Campo.origem) {
      _origem = null;
    } else {
      _destino = null;
    }

    if (texto.trim().length < 3) {
      setState(() {
        _buscandoEm = campo;
        _sugestoes = const [];
        _buscandoSugestoes = false;
      });
      return;
    }

    setState(() {
      _buscandoEm = campo;
      _buscandoSugestoes = true;
      _erro = null;
    });
    _espera = Timer(const Duration(milliseconds: 600), () => _buscar(campo, texto));
  }

  Future<void> _buscar(_Campo campo, String texto) async {
    _espera?.cancel();
    final pedido = ++_pedido;

    setState(() {
      _buscandoEm = campo;
      _buscandoSugestoes = true;
      _erro = null;
    });

    try {
      final lista = await _servico.buscarLugares(texto);
      if (!mounted || pedido != _pedido) return; // chegou uma busca mais nova
      setState(() {
        _sugestoes = lista;
        _buscandoSugestoes = false;
        if (lista.isEmpty) _erro = 'Nenhum endereço encontrado no Recife.';
      });
    } on ErroRota catch (e) {
      if (mounted && pedido == _pedido) {
        setState(() {
          _buscandoSugestoes = false;
          _erro = e.mensagem;
        });
      }
    }
  }

  /// Ao tocar num campo, as sugestões do outro campo somem.
  void _focar(_Campo campo) {
    if (_buscandoEm == campo) return;
    _espera?.cancel();
    _pedido++;
    setState(() {
      _buscandoEm = campo;
      _sugestoes = const [];
      _buscandoSugestoes = false;
    });
  }

  void _fecharSugestoes() {
    _espera?.cancel();
    _pedido++;
    setState(() {
      _buscandoEm = null;
      _sugestoes = const [];
      _buscandoSugestoes = false;
    });
  }

  /// Opção fixa no topo das sugestões da origem.
  void _usarMinhaLocalizacao() {
    _textoOrigem.clear();
    _origem = null;
    _fecharSugestoes();
    FocusScope.of(context).unfocus();
  }

  void _escolherLugar(Lugar l) {
    setState(() {
      if (_buscandoEm == _Campo.origem) {
        _origem = l;
        _textoOrigem.text = _resumo(l.nome);
      } else {
        _destino = l;
        _textoDestino.text = _resumo(l.nome);
      }
      _buscandoEm = null;
      _sugestoes = const [];
      _buscandoSugestoes = false;
    });
    _pedido++;
    FocusScope.of(context).unfocus();
  }

  /// Toque longo no mapa define o destino.
  void _destinoNoMapa(TapPosition _, LatLng ponto) {
    setState(() {
      _destino = Lugar('Ponto no mapa', ponto);
      _textoDestino.text = 'Ponto no mapa';
      _buscandoEm = null;
      _sugestoes = const [];
    });
  }

  // ------------------------------------------------------------------ rota

  Future<void> _tracar() async {
    if (_destino == null) {
      setState(() => _erro = 'Escolha o destino (busque o endereço ou toque e segure no mapa).');
      return;
    }

    _espera?.cancel();
    _pedido++;
    setState(() {
      _carregando = true;
      _erro = null;
      _acidenteAberto = null;
      _buscandoEm = null;
      _sugestoes = const [];
      _buscandoSugestoes = false;
    });

    try {
      final origem = _origem?.ponto ?? await LocalizacaoService().posicaoAtual();
      final rotas = await _servico.calcularRotas(origem, _destino!.ponto);

      final linhasCiclo = [
        for (final l in [...c.linhasCiclovia, ...c.linhasCiclofaixa]) l.points,
      ];
      final avaliacoes = avaliarRotas(rotas, c.acidentes, linhasCiclo);

      if (!mounted) return;
      setState(() {
        _avaliacoes = avaliacoes;
        _escolhida = 0;
        _origem ??= Lugar('Minha localização', origem);
      });
      _enquadrar();
    } on ErroRota catch (e) {
      if (mounted) setState(() => _erro = e.mensagem);
    } on ErroLocalizacao catch (e) {
      if (mounted) setState(() => _erro = '${e.mensagem} Ou digite o endereço de origem.');
    } finally {
      if (mounted) setState(() => _carregando = false);
    }
  }

  void _enquadrar() {
    if (_avaliacoes.isEmpty) return;
    _mapa.fitCamera(CameraFit.bounds(
      bounds: LatLngBounds.fromPoints(_avaliacoes[_escolhida].rota.pontos),
      padding: const EdgeInsets.fromLTRB(40, 40, 40, 200),
    ));
  }

  void _limpar() {
    setState(() {
      _origem = null;
      _destino = null;
      _textoOrigem.clear();
      _textoDestino.clear();
      _avaliacoes = const [];
      _erro = null;
      _acidenteAberto = null;
    });
  }

  // ------------------------------------------------------------------ tela

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final atual = _avaliacoes.isEmpty ? null : _avaliacoes[_escolhida];

    return ColoredBox(
      color: tema.colorScheme.surfaceContainerLow,
      child: SafeArea(
        bottom: false,
        child: Column(
          children: [
            SizedBox(
              height: 64,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Row(
                  children: [
                    Expanded(
                      child: Text('Rotas',
                          style: tema.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
                    ),
                    if (_avaliacoes.isNotEmpty || _destino != null)
                      TextButton(onPressed: _limpar, child: const Text('Limpar')),
                  ],
                ),
              ),
            ),

            // Origem e destino
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Column(
                children: [
                  _CampoEndereco(
                    controller: _textoOrigem,
                    icone: Icons.my_location,
                    cor: _corOrigem,
                    dica: 'Minha localização',
                    aoDigitar: (t) => _aoDigitar(_Campo.origem, t),
                    aoTocar: () => _focar(_Campo.origem),
                    aoBuscar: (t) {
                      // campo vazio = volta a usar a localização do celular
                      if (t.trim().isEmpty) {
                        _usarMinhaLocalizacao();
                      } else {
                        _buscar(_Campo.origem, t);
                      }
                    },
                  ),
                  const SizedBox(height: 8),
                  _CampoEndereco(
                    controller: _textoDestino,
                    icone: Icons.flag,
                    cor: _corDestino,
                    dica: 'Para onde? (ou toque e segure no mapa)',
                    aoDigitar: (t) => _aoDigitar(_Campo.destino, t),
                    aoTocar: () => _focar(_Campo.destino),
                    aoBuscar: (t) => _buscar(_Campo.destino, t),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _carregando ? null : _tracar,
                      icon: _carregando
                          ? const SizedBox(
                              width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.alt_route),
                      label: Text(_carregando ? 'Calculando…' : 'Traçar rota'),
                    ),
                  ),
                  if (_erro != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(_erro!, style: TextStyle(color: tema.colorScheme.error)),
                    ),
                ],
              ),
            ),

            Expanded(
              child: Stack(
                children: [
                  FlutterMap(
                    mapController: _mapa,
                    options: MapOptions(
                      initialCenter: const LatLng(-8.0476, -34.877), // Recife
                      initialZoom: 13,
                      onLongPress: _destinoNoMapa,
                      onTap: (_, __) {
                        if (_buscandoEm != null) {
                          _fecharSugestoes();
                          FocusScope.of(context).unfocus();
                        }
                      },
                    ),
                    children: [
                      TileLayer(
                        urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                        userAgentPackageName: 'br.bikesafe.app',
                      ),
                      // Só a rota escolhida (troca ao tocar em outro cartão)
                      if (atual != null)
                        PolylineLayer(polylines: [
                          Polyline(
                            points: atual.rota.pontos,
                            color: _escolhida == 0 ? _corRotaSegura : tema.colorScheme.primary,
                            strokeWidth: 6,
                            borderColor: Colors.white,
                            borderStrokeWidth: 2,
                          ),
                        ]),

                      MarkerLayer(markers: [
                        // Acidentes no caminho da rota escolhida
                        if (atual != null)
                          for (final a in atual.acidentes)
                            Marker(
                              point: a.ponto,
                              width: 22,
                              height: 22,
                              child: GestureDetector(
                                onTap: () => setState(() => _acidenteAberto = a),
                                child: Container(
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: _corAcidente,
                                    border: Border.all(color: Colors.white, width: 3),
                                  ),
                                ),
                              ),
                            ),
                        if (_origem != null) _pino(_origem!.ponto, Icons.trip_origin, _corOrigem),
                        if (_destino != null) _pino(_destino!.ponto, Icons.flag, _corDestino),
                      ]),

                      const RichAttributionWidget(
                        attributions: [TextSourceAttribution('© OpenStreetMap')],
                      ),
                    ],
                  ),

                  // Sugestões da busca por cima do mapa
                  if (_buscandoEm != null &&
                      (_sugestoes.isNotEmpty ||
                          _buscandoSugestoes ||
                          _buscandoEm == _Campo.origem))
                    Positioned(
                      left: 16,
                      right: 16,
                      top: 0,
                      child: Material(
                        elevation: 4,
                        borderRadius: BorderRadius.circular(12),
                        clipBehavior: Clip.antiAlias,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 320),
                          child: ListView(
                            shrinkWrap: true,
                            padding: EdgeInsets.zero,
                            children: [
                              if (_buscandoEm == _Campo.origem)
                                ListTile(
                                  dense: true,
                                  leading: const Icon(Icons.my_location, color: _corOrigem),
                                  title: const Text('Minha localização'),
                                  onTap: _usarMinhaLocalizacao,
                                ),
                              if (_buscandoSugestoes)
                                const ListTile(
                                  dense: true,
                                  leading: SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(strokeWidth: 2),
                                  ),
                                  title: Text('Buscando endereços…'),
                                ),
                              for (final l in _sugestoes)
                                ListTile(
                                  dense: true,
                                  leading: const Icon(Icons.place_outlined),
                                  title: Text(_resumo(l.nome),
                                      maxLines: 1, overflow: TextOverflow.ellipsis),
                                  subtitle: Text(l.nome,
                                      maxLines: 1, overflow: TextOverflow.ellipsis),
                                  onTap: () => _escolherLugar(l),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),

                  // Cartões das rotas
                  if (_avaliacoes.isNotEmpty && _acidenteAberto == null)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 16,
                      child: SizedBox(
                        height: 150,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          itemCount: _avaliacoes.length,
                          separatorBuilder: (_, __) => const SizedBox(width: 10),
                          itemBuilder: (_, i) => _CartaoRota(
                            avaliacao: _avaliacoes[i],
                            numero: i + 1,
                            maisSegura: i == 0,
                            selecionada: i == _escolhida,
                            aoTocar: () {
                              setState(() => _escolhida = i);
                              _enquadrar();
                            },
                          ),
                        ),
                      ),
                    ),

                  // Detalhe de um acidente do caminho
                  if (_acidenteAberto != null) ...[
                    Positioned.fill(
                      child: GestureDetector(
                        onTap: () => setState(() => _acidenteAberto = null),
                        child: ColoredBox(color: Colors.black.withValues(alpha: 0.28)),
                      ),
                    ),
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: Detalhe(_acidenteAberto!,
                          onFechar: () => setState(() => _acidenteAberto = null)),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Marker _pino(LatLng p, IconData icone, Color cor) => Marker(
        point: p,
        width: 36,
        height: 36,
        alignment: Alignment.topCenter,
        child: Icon(icone, color: cor, size: 32),
      );
}

/// "Rua da Aurora, 123, Boa Vista, Recife, ..." -> "Rua da Aurora, 123, Boa Vista"
String _resumo(String nome) => nome.split(', ').take(3).join(', ');

String _decimal(double v) => v.toStringAsFixed(1).replaceAll('.', ',');

class _CampoEndereco extends StatelessWidget {
  const _CampoEndereco({
    required this.controller,
    required this.icone,
    required this.cor,
    required this.dica,
    required this.aoBuscar,
    required this.aoDigitar,
    required this.aoTocar,
  });

  final TextEditingController controller;
  final IconData icone;
  final Color cor;
  final String dica;
  final ValueChanged<String> aoBuscar;
  final ValueChanged<String> aoDigitar;
  final VoidCallback aoTocar;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return TextField(
      controller: controller,
      textInputAction: TextInputAction.search,
      onSubmitted: aoBuscar,
      onChanged: aoDigitar,
      onTap: aoTocar,
      decoration: InputDecoration(
        isDense: true,
        filled: true,
        fillColor: cs.surface,
        prefixIcon: Icon(icone, color: cor),
        hintText: dica,
        suffixIcon: IconButton(
          icon: const Icon(Icons.search),
          onPressed: () => aoBuscar(controller.text),
        ),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }
}

class _CartaoRota extends StatelessWidget {
  const _CartaoRota({
    required this.avaliacao,
    required this.numero,
    required this.maisSegura,
    required this.selecionada,
    required this.aoTocar,
  });

  final AvaliacaoRota avaliacao;
  final int numero;
  final bool maisSegura;
  final bool selecionada;
  final VoidCallback aoTocar;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final n = avaliacao.acidentes.length;

    return GestureDetector(
      onTap: aoTocar,
      child: Container(
        width: 240,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: cs.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selecionada ? (maisSegura ? _corRotaSegura : cs.primary) : cs.outlineVariant,
            width: selecionada ? 2 : 1,
          ),
          boxShadow: const [BoxShadow(blurRadius: 8, color: Color(0x22000000))],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('Rota $numero', style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
                if (maisSegura)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: _corRotaSegura.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Text('Mais segura',
                        style: TextStyle(
                            color: _corRotaSegura, fontSize: 12, fontWeight: FontWeight.w600)),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text('${_decimal(avaliacao.km)} km · ${avaliacao.minutos} min',
                style: const TextStyle(fontSize: 15)),
            const Spacer(),
            Row(children: [
              Icon(Icons.warning_amber_rounded,
                  size: 18, color: n == 0 ? cs.onSurfaceVariant : _corAcidente),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  n == 0 ? 'Sem acidentes no caminho' : '$n acidente${n > 1 ? 's' : ''} no caminho',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ]),
            const SizedBox(height: 4),
            Row(children: [
              Icon(Icons.pedal_bike, size: 18, color: cs.onSurfaceVariant),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '${avaliacao.percCiclovia.round()}% em ciclovia',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ]),
          ],
        ),
      ),
    );
  }
}