// DIM share URL allowlist for new-UI detail actions.
// Implementation lives in destiny2_domain (allowedDimShareUri) so every
// stack shares one host allowlist/parser. Launch gate remains https-only,
// no userinfo, host exactly dim.gg.
export 'package:destiny2_domain/destiny2_domain.dart' show allowedDimShareUri;
