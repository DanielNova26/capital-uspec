import * as zlib from "zlib";
import {digitoVerificacionNit} from "./pp_tesoreria_policy";

// Lectura del RUT (formulario 001 de la DIAN) para prellenar un tercero.
// No hay dependencia de terceros: se descomprimen los flujos del PDF y se
// leen los operadores de texto. Es una ayuda de captura, no una validación:
// todo lo extraído se muestra a Tesorería para confirmarlo antes de guardar,
// y el NIT solo se acepta si su dígito de verificación coincide.

export interface DatosRut {
  tipoDocumento: string;
  documento: string;
  dv: string;
  razonSocial: string;
  direccion: string;
  ciudad: string;
  telefono: string;
  correo: string;
}

function decodificarLiteral(s: string): string {
  let out = "";
  for (let i = 0; i < s.length; i++) {
    const c = s[i];
    if (c !== "\\") {
      out += c; continue;
    }
    const n = s[++i];
    if (n === undefined) break;
    if (/[0-7]/.test(n)) {
      let oct = n;
      while (oct.length < 3 && /[0-7]/.test(s[i + 1] ?? "")) oct += s[++i];
      out += String.fromCharCode(parseInt(oct, 8) & 0xff);
    } else if (n === "n") out += "\n";
    else if (n === "r") out += "\r";
    else if (n === "t") out += "\t";
    else if (n === "b") out += "\b";
    else if (n === "f") out += "\f";
    else if (n === "\r" || n === "\n") {
      if (n === "\r" && s[i + 1] === "\n") i++;
    } else out += n;
  }
  return out;
}

type CMap = Map<number, string>;

function hexAString(hex: string): string {
  const clean = hex.replace(/[^0-9a-fA-F]/g, "");
  let out = "";
  for (let i = 0; i < clean.length; i += 2) {
    out += String.fromCharCode(parseInt(clean.slice(i, i + 2).padEnd(2, "0"), 16));
  }
  return out;
}

function leerCMap(texto: string): CMap {
  const mapa: CMap = new Map();
  const destino = (h: string) => {
    const bytes = h.replace(/[^0-9a-fA-F]/g, "");
    let s = "";
    for (let i = 0; i + 4 <= bytes.length; i += 4) s += String.fromCharCode(parseInt(bytes.slice(i, i + 4), 16));
    return s;
  };
  for (const bloque of texto.matchAll(/beginbfchar([\s\S]*?)endbfchar/g)) {
    for (const m of bloque[1].matchAll(/<([0-9a-fA-F]+)>\s*<([0-9a-fA-F]+)>/g)) {
      mapa.set(parseInt(m[1], 16), destino(m[2]));
    }
  }
  for (const bloque of texto.matchAll(/beginbfrange([\s\S]*?)endbfrange/g)) {
    for (const m of bloque[1].matchAll(/<([0-9a-fA-F]+)>\s*<([0-9a-fA-F]+)>\s*(<[0-9a-fA-F]+>|\[[^\]]*\])/g)) {
      const ini = parseInt(m[1], 16);
      const fin = parseInt(m[2], 16);
      if (fin - ini > 5000) continue;
      if (m[3].startsWith("[")) {
        const items = [...m[3].matchAll(/<([0-9a-fA-F]+)>/g)];
        items.forEach((it, k) => mapa.set(ini + k, destino(it[1])));
      } else {
        const base = m[3].slice(1, -1).replace(/[^0-9a-fA-F]/g, "");
        const inicio = parseInt(base.slice(-4), 16);
        const prefijo = destino(base.slice(0, -4));
        for (let c = ini; c <= fin; c++) mapa.set(c, prefijo + String.fromCharCode(inicio + c - ini));
      }
    }
  }
  return mapa;
}

// Flujos del PDF ya descomprimidos (los que no se pueden leer se omiten).
export function flujosPdf(pdf: Buffer): string[] {
  const raw = pdf.toString("latin1");
  const flujos: string[] = [];
  let desde = 0;
  for (;;) {
    const i = raw.indexOf("stream", desde);
    if (i < 0) break;
    desde = i + 6;
    if (raw.slice(i - 3, i) === "end") continue;
    const dictIni = raw.lastIndexOf("<<", i);
    const dict = dictIni >= 0 ? raw.slice(dictIni, i) : "";
    let ini = i + 6;
    if (raw[ini] === "\r") ini++;
    if (raw[ini] === "\n") ini++;
    const fin = raw.indexOf("endstream", ini);
    if (fin < 0) break;
    const bytes = pdf.subarray(ini, fin);
    desde = fin + 9;
    if (/\/(Image|XObject\s*\/Subtype\s*\/Image)|\/DCTDecode|\/JPXDecode/.test(dict)) continue;
    try {
      const datos = /\/FlateDecode/.test(dict)
        ? zlib.inflateSync(bytes, {finishFlush: zlib.constants.Z_SYNC_FLUSH})
        : bytes;
      flujos.push(datos.toString("latin1"));
    } catch {
      // Flujo cifrado o dañado: se ignora.
    }
  }
  return flujos;
}

// Texto visible de los flujos de contenido, una línea por renglón del PDF.
export function textoPdf(pdf: Buffer): string {
  const flujos = flujosPdf(pdf);
  const cmap: CMap = new Map();
  for (const f of flujos) {
    if (f.includes("begincmap")) for (const [k, v] of leerCMap(f)) if (!cmap.has(k)) cmap.set(k, v);
  }
  const lineas: string[] = [];
  for (const f of flujos) {
    if (!/\bBT\b/.test(f) || f.includes("begincmap")) continue;
    let linea = "";
    let y: number | null = null;
    const nums: number[] = [];
    const emitir = () => {
      if (linea.trim()) lineas.push(linea.replace(/\s+/g, " ").trim());
      linea = "";
    };
    const decodHex = (h: string) => {
      const clean = h.replace(/[^0-9a-fA-F]/g, "");
      if (cmap.size && clean.length % 4 === 0) {
        let s = "";
        let ok = true;
        for (let i = 0; i < clean.length; i += 4) {
          const v = cmap.get(parseInt(clean.slice(i, i + 4), 16));
          if (v === undefined) {
            ok = false; break;
          }
          s += v;
        }
        if (ok) return s;
      }
      return hexAString(h);
    };
    const re = /\((?:\\.|[^\\)])*\)|<[0-9a-fA-F\s]*>|\[|\]|-?\d*\.?\d+|[A-Za-z'"*]+|\S/g;
    let enArreglo = false;
    let partes = "";
    for (const m of f.matchAll(re)) {
      const t = m[0];
      if (t.startsWith("(")) {
        const s = decodificarLiteral(t.slice(1, -1));
        if (enArreglo) partes += s; else linea += s;
        continue;
      }
      if (t.startsWith("<") && t !== "<") {
        const s = decodHex(t.slice(1, -1));
        if (enArreglo) partes += s; else linea += s;
        continue;
      }
      if (t === "[") {
        enArreglo = true; partes = ""; continue;
      }
      if (t === "]") {
        enArreglo = false; continue;
      }
      if (/^-?\d*\.?\d+$/.test(t)) {
        if (enArreglo && Number(t) < -180) partes += " ";
        else nums.push(Number(t));
        if (nums.length > 8) nums.shift();
        continue;
      }
      if (t === "TJ") {
        linea += partes; partes = "";
      } else if (t === "Tm") {
        const ny = nums[nums.length - 1];
        if (y !== null && Math.abs(ny - y) > 2) emitir(); else linea += " ";
        y = ny;
      } else if (t === "Td" || t === "TD") {
        const dy = nums[nums.length - 1];
        if (Math.abs(dy) > 2) {
          emitir(); y = (y ?? 0) + dy;
        } else {
          linea += " ";
        }
      } else if (t === "T*" || t === "'" || t === "\"") {
        emitir();
      } else if (t === "ET") {
        linea += " ";
      }
      nums.length = 0;
    }
    emitir();
  }
  return lineas.join("\n");
}

const sinTildes = (s: string) => s.normalize("NFD").replace(/[̀-ͯ]/g, "");

function despuesDe(lineas: string[], etiqueta: RegExp): string {
  for (let i = 0; i < lineas.length; i++) {
    const m = etiqueta.exec(sinTildes(lineas[i]));
    if (!m) continue;
    const resto = lineas[i].slice(m.index + m[0].length).replace(/^[\s.:\d]+(?=\D)/, "").trim();
    if (resto.length > 2) return resto;
    const sig = (lineas[i + 1] ?? "").trim();
    if (sig && !/^\d{1,2}\.\s/.test(sig)) return sig;
  }
  return "";
}

// Interpreta el texto del RUT. Solo devuelve un NIT si su DV coincide.
export function interpretarRut(texto: string): DatosRut {
  const lineas = texto.split("\n").map((l) => l.trim()).filter(Boolean);
  const plano = texto.replace(/\s+/g, " ");
  const correo = (/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/.exec(plano)?.[0] ?? "").toLowerCase();

  let documento = "";
  let dv = "";
  // Dígitos sueltos o separados por espacios ("9 0 0 1 2 3 4 5 6 7"), seguidos del DV.
  for (const m of plano.matchAll(/(?:\d[ ]?){6,10}\s*[- ]\s*\d(?!\d)/g)) {
    const digitos = m[0].replace(/\D/g, "");
    const n = digitos.slice(0, -1);
    const d = digitos.slice(-1);
    if (n.length >= 6 && n.length <= 10 && digitoVerificacionNit(n) === d) {
      documento = n; dv = d; break;
    }
  }

  const razon = despuesDe(lineas, /raz[o]n social/i);
  const nombres = [/primer apellido/i, /segundo apellido/i, /primer nombre/i, /otros nombres/i]
    .map((r) => despuesDe(lineas, r)).filter((v) => v && !/apellido|nombre/i.test(sinTildes(v)));
  const razonSocial = (razon && !/^\d+\./.test(razon) ? razon : nombres.join(" ")).slice(0, 160);
  const direccion = despuesDe(lineas, /direcci[o]n principal/i).slice(0, 160);
  const ciudad = despuesDe(lineas, /ciudad\s*\/?\s*municipio/i).replace(/\d+/g, "").trim().slice(0, 80);
  const compacto = sinTildes(plano).replace(/(\d) (?=\d)/g, "$1");
  const telefono = /telefono\s*1?\D{0,20}?(3\d{9}|60\d{8}|\d{7,10})(?!\d)/i.exec(compacto)?.[1] ??
    /(?<!\d)(3\d{9}|60\d{8})(?!\d)/.exec(compacto)?.[1] ?? "";
  return {
    tipoDocumento: documento && razon ? "NIT" : documento ? "CC" : "",
    documento,
    dv: documento && razon ? dv : documento ? "0" : "",
    razonSocial,
    direccion,
    ciudad,
    telefono,
    correo,
  };
}

export function leerRutPdf(pdf: Buffer): DatosRut & {textoLeido: boolean} {
  const texto = textoPdf(pdf);
  return {...interpretarRut(texto), textoLeido: texto.replace(/\s/g, "").length > 40};
}
