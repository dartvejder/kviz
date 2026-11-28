// Jedna banka po izolatu: JSON se parsira jednom pri pokretanju Workera.
import podaci from "../build/pitanja.json";
import { Banka, type Zapis } from "./banka";

export const banka = new Banka(podaci as unknown as Zapis[]);
