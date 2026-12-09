package db

import (
	"net/url"

	"gorm.io/gorm"
)

type Config struct {
	Enabled    bool         `default:"false"`
	DSN        string       `default:"file:data/data.db?cache=shared&mode=rwc&_busy_timeout=5000&_journal_mode=WAL"`
	GormConfig *gorm.Config `default:"{}"`
}

// redactDSN 隐去 DSN 中的凭证(userinfo),仅保留 scheme/host 便于排障,
// 避免组件初始化日志外泄数据库/中间件口令。
func redactDSN(dsn string) string {
	u, err := url.Parse(dsn)
	if err != nil || u.Host == "" {
		return dsn // 非 URL 形式(如 sqlite 文件路径),本就无凭证,原样记录
	}
	u.User = nil
	return u.String()
}
