/// The client the REST calls are made with.
///
/// On a phone it tells a server that cannot be reached from one that is there
/// and says nothing: making the connection has a time limit of its own, shorter
/// than the one for the answer. A phone without internet runs into the first, a
/// server that is still starting behind its hosting's front door into the second
/// — see `ApiException.noAnswer`. A browser does not say which it was.
library;

export 'http_connect_web.dart' if (dart.library.io) 'http_connect_io.dart';
