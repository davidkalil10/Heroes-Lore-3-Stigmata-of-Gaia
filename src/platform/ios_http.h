#pragma once

#include "net_http.h"

#include <string>

namespace hl3 {

HttpResponse ios_http_execute(
    const std::string& method,
    const std::string& url,
    const HttpHeaders& headers,
    const std::string& body,
    double timeout_sec);

void ios_open_url(const std::string& url);

}  // namespace hl3
