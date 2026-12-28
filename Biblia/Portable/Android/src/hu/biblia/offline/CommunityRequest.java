package hu.biblia.offline;

import android.content.Context;
import org.json.JSONObject;
import org.json.JSONException;
import javax.net.ssl.*;
import java.io.*;
import java.net.URI;
import java.nio.charset.StandardCharsets;
import java.security.KeyStore;
import java.security.cert.CertificateFactory;

final class CommunityRequest {
    static JSONObject execute(Context context, String id, String address, String method, String token, String body) {
        HttpsURLConnection connection = null;
        int status = 0;
        String result;
        try {
            URI uri = new URI(address);
            if (!"https".equals(uri.getScheme()) || uri.getHost() == null || uri.getUserInfo() != null || uri.getQuery() != null || uri.getFragment() != null ||
                !uri.getRawPath().matches("/v1/[a-z]+") || !"POST".equals(method)) throw new IOException("Invalid branch request.");
            connection = (HttpsURLConnection)uri.toURL().openConnection();
            if (uri.getPort() == 8764 && (uri.getHost().equals("127.0.0.1") || uri.getHost().equals("127.0.0.2"))) {
                KeyStore anchors = KeyStore.getInstance(KeyStore.getDefaultType());
                anchors.load(null);
                try (InputStream cert = context.getResources().openRawResource(R.raw.biblia_ca)) {
                    anchors.setCertificateEntry("Bible", CertificateFactory.getInstance("X.509").generateCertificate(cert));
                }
                TrustManagerFactory trust = TrustManagerFactory.getInstance(TrustManagerFactory.getDefaultAlgorithm());
                trust.init(anchors);
                SSLContext ssl = SSLContext.getInstance("TLS");
                ssl.init(null, trust.getTrustManagers(), null);
                connection.setSSLSocketFactory(ssl.getSocketFactory());
            }
            connection.setInstanceFollowRedirects(false);
            connection.setConnectTimeout(12000);
            connection.setReadTimeout(12000);
            connection.setRequestMethod("POST");
            connection.setRequestProperty("Content-Type", "application/json");
            if (!token.isEmpty()) connection.setRequestProperty("Authorization", "Bearer " + token);
            connection.setDoOutput(true);
            try (OutputStream out = connection.getOutputStream()) { out.write(body.getBytes(StandardCharsets.UTF_8)); }
            status = connection.getResponseCode();
            InputStream response = status >= 400 ? connection.getErrorStream() : connection.getInputStream();
            StringBuilder text = new StringBuilder();
            if (response != null) try (java.io.Reader in = new InputStreamReader(response, StandardCharsets.UTF_8)) {
                char[] buffer = new char[4096];
                for (int n; (n = in.read(buffer)) != -1;) text.append(buffer, 0, n);
            }
            result = text.toString();
        } catch (Exception e) {
            status = 0;
            result = "The server is not available. Check the address and network connection.";
        } finally { if (connection != null) connection.disconnect(); }
        JSONObject detail = new JSONObject();
        try { detail.put("id", id).put("status", status).put("body", result); }
        catch (JSONException e) { throw new IllegalStateException(e); }
        return detail;
    }
}
