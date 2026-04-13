function getToken(r) {
    var fs = require("fs");
    return fs.readFileSync("/snowflake/session/token").toString().trim();
}

export default { getToken };
