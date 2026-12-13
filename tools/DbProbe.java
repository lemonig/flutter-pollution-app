import java.sql.*;

public class Probe {
    public static void main(String[] args) throws Exception {
        String url = "jdbc:mysql://192.168.168.9:3306/water_pollute_source"
                + "?useUnicode=true&characterEncoding=utf8&serverTimezone=Asia/Shanghai"
                + "&useSSL=false&allowPublicKeyRetrieval=true&connectTimeout=5000";
        try (Connection c = DriverManager.getConnection(url, "sqluser", "Grean@123");
             Statement s = c.createStatement()) {

            System.out.println("== 连接成功 ==");
            q(s, "SELECT VERSION() AS ver, @@sql_mode AS sql_mode, "
               + "@@lower_case_table_names AS lctn, @@time_zone AS tz, @@transaction_isolation AS iso");

            q(s, "SELECT COUNT(*) AS cnt FROM z_demo_dispatch");

            System.out.println("\n== z_demo_dispatch 索引 ==");
            try (ResultSet rs = s.executeQuery("SHOW INDEX FROM z_demo_dispatch")) {
                while (rs.next()) {
                    System.out.printf("  %-30s seq=%s non_unique=%s col=%s%n",
                            rs.getString("Key_name"), rs.getString("Seq_in_index"),
                            rs.getString("Non_unique"), rs.getString("Column_name"));
                }
            }

            System.out.println("\n== 关键表字符集 ==");
            try (ResultSet rs = s.executeQuery(
                    "SELECT TABLE_NAME, TABLE_COLLATION, TABLE_ROWS FROM information_schema.TABLES "
                  + "WHERE TABLE_SCHEMA='water_pollute_source' AND TABLE_NAME IN "
                  + "('z_demo_dispatch','station_visit','user','user_station_auth',"
                  + "'e_consumable_replacement_record','e_equipment_repair_record',"
                  + "'e_calibration_and_check_record','wf_inspection')")) {
                while (rs.next()) {
                    System.out.printf("  %-38s %-24s rows=%s%n",
                            rs.getString(1), rs.getString(2), rs.getString(3));
                }
            }

            System.out.println("\n== 是否已存在 app_ / work_order_ 前缀表 ==");
            try (ResultSet rs = s.executeQuery(
                    "SELECT TABLE_NAME FROM information_schema.TABLES "
                  + "WHERE TABLE_SCHEMA='water_pollute_source' AND "
                  + "(TABLE_NAME LIKE 'app\\_%' OR TABLE_NAME LIKE 'work\\_order\\_%')")) {
                boolean any = false;
                while (rs.next()) { any = true; System.out.println("  " + rs.getString(1)); }
                if (!any) System.out.println("  （无）");
            }

            System.out.println("\n== 待办查询执行计划（模拟 App 首页）==");
            try (ResultSet rs = s.executeQuery(
                    "EXPLAIN SELECT id, station_id, task_status FROM z_demo_dispatch "
                  + "WHERE order_taker_id = 1 AND task_status = 0 "
                  + "ORDER BY task_time DESC LIMIT 20")) {
                while (rs.next()) {
                    System.out.printf("  type=%s key=%s rows=%s extra=%s%n",
                            rs.getString("type"), rs.getString("key"),
                            rs.getString("rows"), rs.getString("Extra"));
                }
            }
        }
    }

    static void q(Statement s, String sql) {
        try (ResultSet rs = s.executeQuery(sql)) {
            ResultSetMetaData m = rs.getMetaData();
            while (rs.next()) {
                StringBuilder sb = new StringBuilder("  ");
                for (int i = 1; i <= m.getColumnCount(); i++) {
                    sb.append(m.getColumnLabel(i)).append("=").append(rs.getString(i)).append("  ");
                }
                System.out.println(sb);
            }
        } catch (SQLException e) {
            System.out.println("  [查询失败] " + e.getMessage());
        }
    }
}
