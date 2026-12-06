# Licencias de dependencias del Game Reader

Auditoría del grafo restaurado para `tool/game-reader-poc` (`net10.0`) en la consolidación de Fase 7. Se cotejaron las 43 bibliotecas del `project.assets.json` con los `.nuspec`, los textos incluidos en la caché local y los avisos oficiales de CUE4Parse. Esta lista describe el entorno restaurado, no autoriza redistribuir paquetes o datos de los juegos.

Fase 7 no añade paquetes ni incluye binarios NuGet en el commit. El proyecto conserva referencias de paquete; el push de código fuente al remoto privado no distribuye esos binarios. Si se distribuye una compilación, deben acompañarse y cumplirse los avisos y términos aplicables descritos abajo.

## Inventario restaurado

| Licencia declarada o texto verificado | Paquetes y versiones |
| --- | --- |
| Apache-2.0, según metadatos NuGet | `CUE4Parse` 1.2.2.202612; `CUE4Parse-Conversion` 1.2.2.202612; `Serilog` 4.3.1; `Serilog.Sinks.Console` 6.1.1 |
| MIT, según metadatos NuGet o el aviso oficial de CUE4Parse | `AssetRipper.TextureDecoder` 2.6.2; `Berrysoft.XXTea` 4.0.9; `BouncyCastle.Cryptography` 2.6.2; `CommunityToolkit.HighPerformance` 8.4.2; `Fmod5Sharp` 3.1.0; `GenericReader` 2.3.0; `IndexRange` 1.1.0; `Infrablack.UE4Config` 0.7.2.97; `K4os.Compression.LZ4` 1.3.8; `K4os.Compression.LZ4.Streams` 1.3.8; `K4os.Hash.xxHash` 1.0.8; `LZMA-SDK` 22.1.1; `MemoryPack` 1.21.4; `MemoryPack.Core` 1.21.4; `MemoryPack.Generator` 1.21.4; `Microsoft.Bcl.Memory` 11.0.0; `NAudio.Core` 2.2.1; `Newtonsoft.Json` 13.0.4; `OffiUtils` 3.2.0; `OggVorbisEncoder` 1.2.2; `Oodle.NET` 2.2.0; `OodleSharp` 0.0.1; `SharpGLTF.Core` 1.0.6; `SharpGLTF.Runtime` 1.0.6; `SharpGLTF.Toolkit` 1.0.6; `SkiaSharp` 2.88.9; `SkiaSharp.NativeAssets.macOS` 2.88.9; `SkiaSharp.NativeAssets.Win32` 2.88.9; `SubstreamSharp` 1.0.3; `System.IO.Hashing` 10.0.8; `System.Numerics.Tensors` 10.0.10; `VGAudio` 2.2.1; `Zlib-ng.NET` 1.2.0; `ZstdSharp.Port` 0.8.8 |
| BSD-2-Clause, según metadatos NuGet | `Blake3` 3.0.2 |
| MIT más condiciones de atribución/branding en `NOTICE` | `FixedMathSharp` 4.0.1 |
| Microsoft .NET Library Software License Terms, presentes en el paquete, más `ThirdPartyNotices.txt` | `Microsoft.NETCore.Platforms` 1.1.0; `NETStandard.Library` 1.6.1 |
| Sin identificador SPDX ni texto de licencia en el paquete; README upstream declara “Public Domain” | `StbImageWriteSharp` 1.16.7. Esta declaración se atribuye al [repositorio del mantenedor](https://github.com/StbSharp/StbImageWriteSharp), no se normaliza como SPDX ni se interpreta como asesoría jurídica. |

La suma corresponde a 43 paquetes resueltos en `net10.0`: 34 MIT, 4 Apache-2.0, 1 BSD-2-Clause, 2 sujetos a los términos redistribuibles de Microsoft, 1 `FixedMathSharp` (MIT con `NOTICE`) y 1 declaración upstream Public Domain. `SixLabors.ImageSharp` 3.2.1 está fijado en la configuración central, pero no figura en el grafo restaurado que reporta `dotnet list package --include-transitive`; por eso no se cuenta entre los 43. Su copia de licencia en la caché es [Six Labors Split License 1.0](https://github.com/SixLabors/ImageSharp/blob/main/LICENSE). Sus términos conceden Apache-2.0 para dependencias transitivas; la dependencia directa queda sujeta a criterios adicionales y a mecanismos de licencia. Si el grafo cambia y pasa a ser directo, hay que revaluar antes de distribuir.

## Condiciones y atribuciones que requieren atención

- Apache-2.0, MIT y BSD-2-Clause conservan sus avisos de copyright, texto de licencia y avisos de terceros en las redistribuciones que incluyan esos componentes. CUE4Parse publica su [NOTICE de terceros](https://github.com/FabianFG/CUE4Parse/blob/master/NOTICE), que enumera dependencias y avisos. Los paquetes SkiaSharp, CommunityToolkit y varios paquetes Microsoft incluyen además sus propios archivos de terceros; deben preservarse al preparar una distribución.
- `FixedMathSharp` incluye MIT, pero su `NOTICE` exige conservar `LICENSE`, `NOTICE` y `COPYRIGHT`; también restringe el uso del nombre/marca del proyecto para sugerir respaldo sin permiso.
- Los dos paquetes Microsoft incluyen términos de “Distributable Code”. El texto permite redistribuir código objeto como parte de los programas propios, sujeto a requisitos del acuerdo (incluidos avisos, términos para distribuidores/usuarios e indemnidad) y restricciones específicas. No son una licencia SPDX abierta; cumplir el acuerdo es condición para redistribuir sus binarios.
- La licencia MIT declarada por `Oodle.NET` o `OodleSharp` cubre el wrapper correspondiente, no concede derechos sobre bibliotecas nativas Oodle, contenido de Grounded ni recursos propietarios de terceros.
- `StbImageWriteSharp` no tiene declaración de licencia en el `.nuspec` ni texto en el paquete; su mantenedor upstream declara Public Domain en el README. Se registra esa evidencia sin convertirla en un identificador SPDX ni afirmar que el paquete incluya un instrumento legal más preciso.
- Los paquetes de códecs/formato pueden incorporar avisos adicionales dentro de sus paquetes o del NOTICE de CUE4Parse. No se deben eliminar esos avisos al generar una futura distribución.

## Seguridad y alcance de esta revisión

La comprobación ejecutada con el SDK local 10.0.404 fue:

```text
dotnet list tool/game-reader-poc package --include-transitive --vulnerable --no-restore
```

NuGet no reportó paquetes vulnerables conocidos para el grafo resuelto en el momento de la consulta. No se restauraron ni actualizaron dependencias durante esta auditoría. La revisión identifica las declaraciones y obligaciones visibles en los artefactos consultados; no es dictamen jurídico ni certificación de compatibilidad con todas las licencias de Aphidex.
