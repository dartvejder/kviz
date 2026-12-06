import 'dart:math';

import 'package:flutter/material.dart';

import 'kontroler.dart';
import 'model.dart';
import '../avatari.dart';

/// Trenutna tema.
KvizTema temaOd(BuildContext context) => _TemaScope.of(context);

/// Daje temu svim ekranima i obnavlja ih kad se tema promeni.
class TemaScope extends StatelessWidget {
  const TemaScope({super.key, required this.builder});
  final Widget Function(BuildContext, KvizTema) builder;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: Teme.i.tema,
    builder: (context, t, _) => _TemaScope(
      tema: t,
      child: Builder(builder: (c) => builder(c, t)),
    ),
  );
}

class _TemaScope extends InheritedWidget {
  const _TemaScope({required this.tema, required super.child});
  final KvizTema tema;

  static KvizTema of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_TemaScope>()?.tema ?? Teme.i.tema.value;

  @override
  bool updateShouldNotify(_TemaScope old) => old.tema != tema;
}

/// Dugme u stilu teme (početni ekran, odgovori, revanš).
class TemaDugme extends StatelessWidget {
  const TemaDugme({
    super.key,
    required this.child,
    this.onTap,
    this.glavno = false,
    this.pozadina,
    this.tekst,
    this.visina = 54,
    this.senka,
    this.obris,
    this.okvir,
    this.poravnanje = MainAxisAlignment.start,
  });

  final Widget child;
  final VoidCallback? onTap;
  final bool glavno;
  final Color? pozadina;
  final Color? tekst;
  final double visina;
  final List<BoxShadow>? senka;

  /// Debeo okvir oko izabranog polja (tema Bojanka).
  final Color? obris;

  /// Ivica od 2 px u ovoj boji umesto ivice teme (zaključan ili pogrešan odgovor).
  final Color? okvir;
  final MainAxisAlignment poravnanje;

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    final r = BorderRadius.circular(t.zaobljenje);
    final ivicaBoja = glavno ? (t.ivicaPrimarna ?? t.ivica) : t.ivica;
    final punaIvica = ivicaBoja != null && t.debljinaIvice > 0 && !(t.isprekidana && !glavno);
    final bojaTeksta = tekst ?? (glavno ? t.naPrimarnoj : t.naPovrsini);
    Widget sadrzaj = Container(
      constraints: BoxConstraints(minHeight: visina),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: pozadina ?? (glavno ? t.primarna : t.povrsina),
        borderRadius: r,
        border: okvir != null
            ? Border.all(color: okvir!, width: max(2, t.debljinaIvice))
            : (punaIvica ? Border.all(color: ivicaBoja, width: t.debljinaIvice) : null),
        boxShadow: senka ?? (glavno ? t.senkaPrimarna : t.senka),
      ),
      child: DefaultTextStyle.merge(
        style: t.tekstStil(velicina: 16, boja: bojaTeksta),
        child: IconTheme.merge(
          data: IconThemeData(color: bojaTeksta, size: 20),
          child: Row(
            mainAxisAlignment: poravnanje,
            children: [Flexible(child: child)],
          ),
        ),
      ),
    );
    if (t.isprekidana && !glavno && ivicaBoja != null && okvir == null) {
      sadrzaj = CustomPaint(foregroundPainter: _Isprekidano(ivicaBoja, t.debljinaIvice, t.zaobljenje), child: sadrzaj);
    }
    if (obris != null) {
      sadrzaj = Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          border: Border.all(color: obris!, width: 3),
          borderRadius: BorderRadius.circular(t.zaobljenje + 5),
        ),
        child: sadrzaj,
      );
    }
    return Material(
      type: MaterialType.transparency,
      child: InkWell(onTap: onTap, borderRadius: r, child: sadrzaj),
    );
  }
}

class _Isprekidano extends CustomPainter {
  _Isprekidano(this.boja, this.debljina, this.zaobljenje);
  final Color boja;
  final double debljina, zaobljenje;

  @override
  void paint(Canvas c, Size v) {
    final p = Paint()
      ..color = boja
      ..style = PaintingStyle.stroke
      ..strokeWidth = debljina;
    final put = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          (Offset.zero & v).deflate(debljina / 2),
          Radius.circular(min(zaobljenje, v.shortestSide / 2)),
        ),
      );
    for (final m in put.computeMetrics()) {
      for (double d = 0; d < m.length; d += 13) {
        c.drawPath(m.extractPath(d, min(d + 7, m.length)), p);
      }
    }
  }

  @override
  bool shouldRepaint(_Isprekidano o) => o.boja != boja || o.debljina != debljina;
}

/// Natpis "Kviz / opšte kulture" u stilu teme.
class LogoTeme extends StatelessWidget {
  const LogoTeme({super.key});

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    var stil = t
        .naslov(velicina: t.logoVelicina / t.skala, boja: t.logoBoja, senke: t.logoSenke)
        .copyWith(letterSpacing: t.logoRazmak, fontStyle: t.logoKurziv ? FontStyle.italic : null, height: 1);
    Widget logo = Text(t.logoTekst, textAlign: TextAlign.center, style: stil);
    if (t.logoGradijent.length >= 2) {
      logo = ShaderMask(
        shaderCallback: (r) => LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: t.logoGradijent,
        ).createShader(r),
        child: Text(
          t.logoTekst,
          textAlign: TextAlign.center,
          style: stil.copyWith(color: Colors.white),
        ),
      );
    }
    return Column(
      children: [
        logo,
        const SizedBox(height: 6),
        Text(
          'OPŠTE KULTURE',
          textAlign: TextAlign.center,
          style: t.tekstStil(velicina: 14, boja: t.podnaslov, tezina: FontWeight.w600).copyWith(letterSpacing: 4),
        ),
      ],
    );
  }
}

/// Kružni tajmer sa preostalim sekundama.
class TajmerTeme extends StatelessWidget {
  const TajmerTeme({super.key, required this.deo, required this.sekunde, this.velicina = 48});
  final double deo;
  final int sekunde;
  final double velicina;

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    // Poslednjih 5 sekundi luk prelazi u narandžasto pa u crveno.
    final hitno = sekunde > 0 && sekunde <= 5;
    final luk = !hitno
        ? null
        : sekunde > 3
        ? const Color(0xFFFF8A3D)
        : t.netacno;
    return SizedBox(
      width: velicina,
      height: velicina,
      child: CustomPaint(
        painter: _Krug(t, deo.clamp(0, 1), luk, velicina / 48),
        child: Center(
          child: Text(
            '$sekunde',
            style: t.naslov(
              velicina: velicina / 3,
              tezina: FontWeight.w900,
              boja: luk ?? (t.zaobljenje == 0 ? t.naPovrsini : t.tekst),
            ),
          ),
        ),
      ),
    );
  }
}

class _Krug extends CustomPainter {
  _Krug(this.t, this.deo, this.hitno, this.razmera);
  final KvizTema t;
  final double deo;

  /// Boja luka pred kraj vremena (null = boje trake teme).
  final Color? hitno;
  final double razmera;

  @override
  void paint(Canvas c, Size v) {
    final kv = t.zaobljenje == 0;
    final r = Offset.zero & v;
    if (kv) {
      c.drawRect(r, Paint()..color = t.povrsina);
      c.drawRect(
        Rect.fromLTWH(0, v.height * (1 - deo), v.width, v.height * deo),
        Paint()..color = hitno ?? t.traka.first,
      );
      c.drawRect(
        r.deflate(1.5),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = t.ivica ?? t.tekst,
      );
      return;
    }
    c.drawCircle(r.center, v.width / 2, Paint()..color = t.tajmerPozadina);
    final debljina = 5 * razmera;
    final luk = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = debljina
      ..strokeCap = StrokeCap.round;
    final krug = r.deflate(debljina / 2 + 1);
    c.drawArc(krug, 0, 2 * pi, false, luk..color = t.tekst.withValues(alpha: .14));
    // Puna boja umesto prelaza: prelaz se na nekim telefonima i na webu crtao sivo.
    c.drawArc(krug, -pi / 2, 2 * pi * deo, false, luk..color = hitno ?? t.traka.first);
  }

  @override
  bool shouldRepaint(_Krug o) => o.deo != deo || o.t != t || o.hitno != hitno;
}

/// Traka preostalog vremena.
class TrakaTeme extends StatelessWidget {
  const TrakaTeme({super.key, required this.deo});
  final double deo;

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    final r = BorderRadius.circular(min(t.zaobljenje, 8));
    return Container(
      height: 8,
      decoration: BoxDecoration(color: t.povrsina, borderRadius: r),
      alignment: Alignment.centerLeft,
      child: FractionallySizedBox(
        widthFactor: deo.clamp(0, 1),
        child: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(colors: t.traka),
            borderRadius: r,
          ),
        ),
      ),
    );
  }
}

/// Slovo odgovora (A, B, C, D).
class SlovoTeme extends StatelessWidget {
  const SlovoTeme(this.slovo, {super.key, this.boja, this.tekst});
  final String slovo;
  final Color? boja;
  final Color? tekst;

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    final providno = t.slovoPozadina.a == 0;
    return Container(
      width: 28,
      height: 28,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: boja ?? t.slovoPozadina,
        borderRadius: BorderRadius.circular(min(t.slovoZaobljenje, 14)),
        border: providno && boja == null ? Border.all(color: t.slovoTekst, width: 1.5) : null,
      ),
      child: Text(
        slovo,
        style: t.naslov(velicina: 13, boja: tekst ?? t.slovoTekst, tezina: FontWeight.w800),
      ),
    );
  }
}

/// Red u tabeli igrača.
class RedTeme extends StatelessWidget {
  const RedTeme({super.key, required this.child, this.ja = false});
  final Widget child;
  final bool ja;

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: t.povrsina2,
        borderRadius: BorderRadius.circular(max(0, t.zaobljenje - 4)),
        border: ja
            ? Border.all(color: t.istaknut, width: 2)
            : (t.ivica != null && t.debljinaIvice >= 1.5 ? Border.all(color: t.ivica!, width: 1) : null),
      ),
      child: DefaultTextStyle.merge(
        style: t.tekstStil(velicina: 14, tezina: FontWeight.w600),
        child: child,
      ),
    );
  }
}

/// Red poretka (tabela tokom kviza, kraj partije, top lista): značka mesta
/// (zlato/srebro/bronza za prva tri), avatar u krugu, ime, traka koliko si
/// blizu vođi i poeni koji se "odbroje" kad se promene.
class RedPoretka extends StatelessWidget {
  const RedPoretka({
    super.key,
    required this.mesto,
    required this.avatar,
    required this.ime,
    required this.poeni,
    this.tekstPoena,
    this.deo,
    this.ispod,
    this.ja = false,
    this.dodatak = const [],
    this.bojaTima,
  });
  final int mesto;
  final String avatar, ime;

  /// Broj koji se animira; [tekstPoena] ga zamenjuje kad nije ceo broj (prosek).
  final int poeni;
  final String? tekstPoena;

  /// 0–1: koliko poena imaš u odnosu na prvog (traka ispod imena).
  final double? deo;

  /// Mali tekst ispod imena (npr. "7 tačnih"), umesto ili pored trake.
  final String? ispod;
  final bool ja;

  /// Ikonice između imena i poena (strelica, +poeni, ×2, kvačica).
  final List<Widget> dodatak;
  final Color? bojaTima;

  static const visina = 58.0;
  static const _medalje = [Color(0xFFF5C542), Color(0xFFC9D3DD), Color(0xFFD9955B)];

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    final r = max(0.0, t.zaobljenje - 4);
    final medalja = mesto >= 1 && mesto <= 3 ? _medalje[mesto - 1] : null;
    final slabo = t.tekst.withValues(alpha: .65);
    return Container(
      height: visina - 6,
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: ja ? Color.alphaBlend(t.istaknut.withValues(alpha: .14), t.povrsina2) : t.povrsina2,
        borderRadius: BorderRadius.circular(r),
        border: ja
            ? Border.all(color: t.istaknut, width: 2)
            : (t.ivica != null && t.debljinaIvice >= 1.5 ? Border.all(color: t.ivica!, width: 1) : null),
        boxShadow: mesto == 1 ? [BoxShadow(color: _medalje[0].withValues(alpha: .28), blurRadius: 14)] : null,
      ),
      child: Row(
        children: [
          // Značka mesta.
          Container(
            width: 28,
            height: 28,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: medalja,
              shape: t.zaobljenje == 0 ? BoxShape.rectangle : BoxShape.circle,
              border: medalja == null ? Border.all(color: slabo, width: 1.2) : null,
            ),
            child: Text(
              '$mesto',
              style: t.naslov(
                velicina: 13,
                tezina: FontWeight.w800,
                boja: medalja != null ? const Color(0xFF3A2A00) : t.naPovrsini,
              ),
            ),
          ),
          const SizedBox(width: 8),
          // Avatar u krugu (u timskoj igri sa obrubom boje tima).
          Container(
            width: 38,
            height: 38,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: t.povrsina,
              shape: t.zaobljenje == 0 ? BoxShape.rectangle : BoxShape.circle,
              border: bojaTima != null ? Border.all(color: bojaTima!, width: 2.5) : null,
            ),
            child: AvatarSlika(avatar, velicina: 22),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  ja ? 'Ti · $ime' : ime,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.tekstStil(velicina: 15, tezina: FontWeight.w800, boja: t.naPovrsini),
                ),
                if (deo != null || ispod != null) const SizedBox(height: 4),
                if (deo != null)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: SizedBox(
                      height: 5,
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(begin: deo, end: deo),
                        duration: const Duration(milliseconds: 700),
                        curve: Curves.easeOutCubic,
                        builder: (_, v, _) => LinearProgressIndicator(
                          value: v.clamp(0, 1),
                          backgroundColor: t.tekst.withValues(alpha: .1),
                          color: medalja ?? (ja ? t.istaknut : t.primarna),
                        ),
                      ),
                    ),
                  )
                else if (ispod != null)
                  Text(
                    ispod!,
                    maxLines: 1,
                    style: t.tekstStil(velicina: 12, tezina: FontWeight.w600, boja: slabo),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          ...dodatak,
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 40),
            child: tekstPoena != null
                ? Text(
                    tekstPoena!,
                    textAlign: TextAlign.right,
                    style: t.naslov(velicina: 18, tezina: FontWeight.w800),
                  )
                : TweenAnimationBuilder<int>(
                    tween: IntTween(begin: poeni, end: poeni),
                    duration: const Duration(milliseconds: 700),
                    curve: Curves.easeOutCubic,
                    builder: (_, v, _) => Text(
                      '$v',
                      textAlign: TextAlign.right,
                      style: t.naslov(velicina: 18, tezina: FontWeight.w800),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

/// Lista redova koji se glatko premeste kad neko pretekne nekog (ključ je id igrača).
class PomicniPoredak extends StatelessWidget {
  const PomicniPoredak({super.key, required this.redovi});

  /// (id, red) po redosledu prikaza.
  final List<(String, Widget)> redovi;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: redovi.length * RedPoretka.visina,
      child: Stack(
        children: [
          for (final (k, (id, red)) in redovi.indexed)
            AnimatedPositioned(
              key: ValueKey(id),
              duration: const Duration(milliseconds: 650),
              curve: Curves.easeInOutCubic,
              left: 0,
              right: 0,
              top: k * RedPoretka.visina,
              child: red,
            ),
        ],
      ),
    );
  }
}

/// Okruglo dugme sa ikonom i kratkim natpisom ispod (početni ekran, Prijatelji).
/// [broj] > 0 crta crvenu značku (koliko toga čeka).
class KrugDugme extends StatelessWidget {
  const KrugDugme({
    super.key,
    required this.ikona,
    required this.tekst,
    this.onTap,
    this.glavno = false,
    this.broj = 0,
    this.velicina = 60,
  });
  final Widget ikona;
  final String tekst;
  final VoidCallback? onTap;
  final bool glavno;
  final int broj;
  final double velicina;

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    final oblik = t.zaobljenje == 0 ? BoxShape.rectangle : BoxShape.circle;
    final boja = glavno ? t.naPrimarnoj : t.istaknut;
    return Semantics(
      button: true,
      label: broj > 0 ? '$tekst ($broj)' : tekst,
      excludeSemantics: true,
      child: Opacity(
        opacity: onTap == null ? .55 : 1,
        child: InkWell(
          onTap: onTap,
          customBorder: oblik == BoxShape.circle ? const CircleBorder() : null,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Badge(
                  isLabelVisible: broj > 0,
                  backgroundColor: const Color(0xFFE2463F),
                  textColor: Colors.white,
                  label: Text(broj > 9 ? '9+' : '$broj'),
                  offset: const Offset(2, -2),
                  child: Container(
                    width: velicina,
                    height: velicina,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: oblik,
                      color: glavno ? t.primarna : t.povrsina,
                      border: glavno ? null : Border.all(color: t.ivica ?? t.tekst.withValues(alpha: .18)),
                      boxShadow: glavno ? t.senkaPrimarna : null,
                    ),
                    child: IconTheme.merge(
                      data: IconThemeData(color: boja, size: velicina * .46),
                      child: DefaultTextStyle.merge(
                        style: TextStyle(fontSize: velicina * .4),
                        child: ikona,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  tekst,
                  maxLines: 1,
                  style: t.tekstStil(velicina: 13, tezina: FontWeight.w700, boja: t.tekst.withValues(alpha: .9)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
