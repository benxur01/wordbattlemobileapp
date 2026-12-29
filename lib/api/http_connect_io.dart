import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

/// [connectWithin] is for the name to be found, the connection to be made and
/// its encryption to be agreed on.
http.Client newHttpClient({required Duration connectWithin}) =>
    IOClient(HttpClient()..connectionTimeout = connectWithin);
