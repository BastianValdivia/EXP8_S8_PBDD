-- ================================================================
-- PRY2206 - Semana 8 | Hotel "La Ultima Oportunidad"
-- ================================================================


-- ================================================================
-- SECCION 0: Crear usuario (ejecutar como SYSTEM)
-- ================================================================

CREATE USER PRY2206_PRUEBA3 IDENTIFIED BY "PRY2206.prueba_3"
DEFAULT TABLESPACE USERS
TEMPORARY TABLESPACE TEMP;

ALTER USER PRY2206_PRUEBA3 QUOTA UNLIMITED ON USERS;
GRANT CREATE SESSION TO PRY2206_PRUEBA3;
GRANT RESOURCE TO PRY2206_PRUEBA3;
ALTER USER PRY2206_PRUEBA3 DEFAULT ROLE RESOURCE;


-- ================================================================
-- SECCION 1: Crear tablas y cargar datos del hotel
-- (a partir de aqui, conectado como PRY2206_PRUEBA3)
-- ================================================================

@Script_prueba3_FC.sql


-- ================================================================
-- SECCION 2 - CASO 1
-- Trigger que mantiene actualizada la tabla TOTAL_CONSUMOS
-- cada vez que se inserta, modifica o elimina un consumo.
-- ================================================================

CREATE OR REPLACE TRIGGER TRG_TOTAL_CONSUMOS
AFTER INSERT OR UPDATE OR DELETE ON CONSUMO
FOR EACH ROW
BEGIN

    IF INSERTING THEN
        -- Sumar el nuevo monto al total del huesped
        UPDATE total_consumos
        SET monto_consumos = monto_consumos + :NEW.monto
        WHERE id_huesped = :NEW.id_huesped;

        -- Si el huesped no tenia fila en TOTAL_CONSUMOS, crearla
        IF SQL%ROWCOUNT = 0 THEN
            INSERT INTO total_consumos (id_huesped, monto_consumos)
            VALUES (:NEW.id_huesped, :NEW.monto);
        END IF;

    ELSIF UPDATING THEN
        -- Ajustar la diferencia entre el monto viejo y el nuevo
        UPDATE total_consumos
        SET monto_consumos = monto_consumos - :OLD.monto + :NEW.monto
        WHERE id_huesped = :NEW.id_huesped;

    ELSIF DELETING THEN
        -- Restar el monto del consumo eliminado
        UPDATE total_consumos
        SET monto_consumos = monto_consumos - :OLD.monto
        WHERE id_huesped = :OLD.id_huesped;

    END IF;

END TRG_TOTAL_CONSUMOS;
/


-- ================================================================
-- SECCION 3 - CASO 1
-- Bloque anonimo que prueba el trigger con las 3 operaciones
-- pedidas en el enunciado (insert, delete y update).
-- ================================================================

DECLARE
    v_max_id consumo.id_consumo%TYPE;
BEGIN
    -- Obtener el ultimo ID de consumo para generar el siguiente
    SELECT MAX(id_consumo) INTO v_max_id FROM consumo;

    -- INSERT: nuevo consumo para huesped 340006, reserva 1587, US$150
    INSERT INTO consumo (id_consumo, id_reserva, id_huesped, monto)
    VALUES (v_max_id + 1, 1587, 340006, 150);
    DBMS_OUTPUT.PUT_LINE('Insertado consumo ID ' || (v_max_id + 1) || ' para huesped 340006.');

    -- DELETE: eliminar consumo 11473
    DELETE FROM consumo WHERE id_consumo = 11473;
    DBMS_OUTPUT.PUT_LINE('Eliminado consumo ID 11473.');

    -- UPDATE: cambiar el monto del consumo 10688 a US$95
    UPDATE consumo SET monto = 95 WHERE id_consumo = 10688;
    DBMS_OUTPUT.PUT_LINE('Consumo ID 10688 actualizado a $95.');

    COMMIT;
    DBMS_OUTPUT.PUT_LINE('Operaciones completadas. Consultar TOTAL_CONSUMOS para verificar.');

EXCEPTION
    WHEN OTHERS THEN
        ROLLBACK;
        DBMS_OUTPUT.PUT_LINE('Error en bloque de prueba: ' || SQLERRM);
END;
/


-- ================================================================
-- SECCION 4 - CASO 2
-- Package PKG_HOTEL: contiene la funcion para calcular el monto
-- de tours y una variable publica para acceder al resultado.
-- ================================================================

CREATE OR REPLACE PACKAGE PKG_HOTEL AS

    -- Variable publica: guarda el ultimo monto de tours calculado
    g_monto_tours NUMBER := 0;

    -- Retorna el monto en USD que debe pagar el huesped por tours.
    -- Si no tomo tours, devuelve 0.
    FUNCTION FN_MONTO_TOURS(p_id_huesped IN NUMBER) RETURN NUMBER;

END PKG_HOTEL;
/

CREATE OR REPLACE PACKAGE BODY PKG_HOTEL AS

    FUNCTION FN_MONTO_TOURS(p_id_huesped IN NUMBER) RETURN NUMBER IS
        v_monto NUMBER := 0;
    BEGIN
        -- Suma el valor de cada tour multiplicado por la cantidad de personas
        SELECT NVL(SUM(t.valor_tour * ht.num_personas), 0)
        INTO v_monto
        FROM huesped_tour ht
        JOIN tour t ON ht.id_tour = t.id_tour
        WHERE ht.id_huesped = p_id_huesped;

        g_monto_tours := v_monto;
        RETURN v_monto;

    EXCEPTION
        WHEN OTHERS THEN
            g_monto_tours := 0;
            RETURN 0;
    END FN_MONTO_TOURS;

END PKG_HOTEL;
/


-- ================================================================
-- SECCION 5 - CASO 2
-- FN_AGENCIA: retorna el nombre de la agencia del huesped.
-- Si no tiene agencia o el ID no existe, registra el error en
-- REG_ERRORES y retorna 'NO REGISTRA AGENCIA'.
-- ================================================================

CREATE OR REPLACE FUNCTION FN_AGENCIA(p_id_huesped IN NUMBER)
RETURN VARCHAR2 IS
    v_agencia   agencia.nom_agencia%TYPE;
    v_err_msg   VARCHAR2(512);
BEGIN
    SELECT a.nom_agencia
    INTO v_agencia
    FROM huesped h
    JOIN agencia a ON h.id_agencia = a.id_agencia
    WHERE h.id_huesped = p_id_huesped;

    RETURN v_agencia;

EXCEPTION
    WHEN OTHERS THEN
        -- SQLERRM no se puede usar directo en un INSERT de SQL,
        -- hay que capturarlo primero en una variable PL/SQL
        v_err_msg := SQLERRM;
        INSERT INTO reg_errores (id_error, nomsubprograma, msg_error)
        VALUES (
            sq_error.NEXTVAL,
            'Error en la funcion FN_AGENCIA al recuperar la agencia del huesped con id ' || p_id_huesped,
            v_err_msg
        );
        COMMIT;
        RETURN 'NO REGISTRA AGENCIA';
END FN_AGENCIA;
/


-- ================================================================
-- SECCION 6 - CASO 2
-- FN_CONSUMOS: retorna el total de consumos en USD del huesped
-- desde la tabla TOTAL_CONSUMOS. Si no hay registro, retorna 0
-- y registra el error.
-- ================================================================

CREATE OR REPLACE FUNCTION FN_CONSUMOS(p_id_huesped IN NUMBER)
RETURN NUMBER IS
    v_consumos  NUMBER := 0;
    v_err_msg   VARCHAR2(512);
BEGIN
    SELECT monto_consumos
    INTO v_consumos
    FROM total_consumos
    WHERE id_huesped = p_id_huesped;

    RETURN v_consumos;

EXCEPTION
    WHEN OTHERS THEN
        v_err_msg := SQLERRM;
        INSERT INTO reg_errores (id_error, nomsubprograma, msg_error)
        VALUES (
            sq_error.NEXTVAL,
            'Error en la funcion FN_CONSUMOS al recuperar los consumos del cliente con Id ' || p_id_huesped,
            v_err_msg
        );
        COMMIT;
        RETURN 0;
END FN_CONSUMOS;
/


-- ================================================================
-- SECCION 7 - CASO 2
-- Procedimiento principal que calcula el cobro de cada huesped
-- que se retira en la fecha indicada.
--
-- Logica de calculo (todo en USD, se convierte a CLP al guardar):
--   alojamiento    = (val_habitacion + val_minibar) * estadia
--   consumos       = FN_CONSUMOS
--   tours          = PKG_HOTEL.FN_MONTO_TOURS
--   valor_personas = ROUND(35000 / tipo_cambio) * num_personas
--   monto_acumulado= alojamiento + consumos + valor_personas
--   subtotal       = monto_acumulado + tours
--   desc_consumos  = consumos * % segun TRAMOS_CONSUMOS
--   desc_agencia   = 12% del monto_acumulado (solo VIAJES ALBERTI)
--   total          = subtotal - desc_consumos - desc_agencia
-- ================================================================

CREATE OR REPLACE PROCEDURE PR_CALCULO_HUESPEDES(
    p_fecha       IN DATE,
    p_tipo_cambio IN NUMBER
) IS

    -- Cursor: huespedes cuya fecha de salida coincide con p_fecha
    -- Se agrupa porque un huesped puede tener mas de una habitacion
    CURSOR c_huespedes IS
        SELECT
            h.id_huesped,
            h.appat_huesped || ' ' || h.apmat_huesped || ' ' || h.nom_huesped AS nombre,
            r.id_reserva,
            r.estadia,
            ROUND(SUM(hab.valor_habitacion + hab.valor_minibar) * r.estadia) AS alojamiento_usd
        FROM reserva r
        JOIN huesped h ON r.id_huesped = h.id_huesped
        JOIN detalle_reserva dr ON r.id_reserva = dr.id_reserva
        JOIN habitacion hab ON dr.id_habitacion = hab.id_habitacion
        WHERE r.ingreso + r.estadia = p_fecha
        GROUP BY h.id_huesped,
                 h.appat_huesped, h.apmat_huesped, h.nom_huesped,
                 r.id_reserva, r.estadia;

    -- Variables de trabajo (todo en USD hasta el momento de guardar)
    v_agencia          agencia.nom_agencia%TYPE;
    v_consumos_usd     NUMBER := 0;
    v_tours_usd        NUMBER := 0;
    v_num_personas     NUMBER := 0;
    v_valor_pers_usd   NUMBER := 0;
    v_monto_acum_usd   NUMBER := 0;   -- base para el descuento de agencia
    v_subtotal_usd     NUMBER := 0;
    v_pct_consumos     NUMBER := 0;
    v_desc_cons_usd    NUMBER := 0;
    v_desc_agen_usd    NUMBER := 0;
    v_total_usd        NUMBER := 0;

BEGIN

    -- Limpiar tablas de resultado y errores para poder re-ejecutar
    DELETE FROM detalle_diario_huespedes;
    DELETE FROM reg_errores;
    DBMS_OUTPUT.PUT_LINE('Procesando huespedes con salida el ' || TO_CHAR(p_fecha, 'DD/MM/YYYY') || '...');

    FOR reg IN c_huespedes LOOP

        -- Obtener agencia (si falla, queda en REG_ERRORES)
        v_agencia := FN_AGENCIA(reg.id_huesped);

        -- Consumos en USD
        v_consumos_usd := FN_CONSUMOS(reg.id_huesped);

        -- Tours en USD via el package
        v_tours_usd := PKG_HOTEL.FN_MONTO_TOURS(reg.id_huesped);

        -- Cantidad de personas registradas en tours
        SELECT NVL(SUM(ht.num_personas), 0)
        INTO v_num_personas
        FROM huesped_tour ht
        WHERE ht.id_huesped = reg.id_huesped;

        -- $35.000 CLP por persona, convertido a USD
        v_valor_pers_usd := ROUND(35000 / p_tipo_cambio) * v_num_personas;

        -- Monto acumulado: base sobre la que se aplican los descuentos
        -- Segun regla de negocio = alojamiento + consumos + valor por persona
        v_monto_acum_usd := reg.alojamiento_usd
                          + v_consumos_usd
                          + v_valor_pers_usd;

        -- Subtotal: monto acumulado mas tours
        v_subtotal_usd := v_monto_acum_usd + v_tours_usd;

        -- Descuento por tramo segun el monto de consumos
        BEGIN
            SELECT pct
            INTO v_pct_consumos
            FROM tramos_consumos
            WHERE v_consumos_usd BETWEEN vmin_tramo AND vmax_tramo;
        EXCEPTION
            WHEN NO_DATA_FOUND THEN v_pct_consumos := 0;
        END;

        v_desc_cons_usd := ROUND(v_consumos_usd * v_pct_consumos);

        -- Descuento del 12% solo para VIAJES ALBERTI, sobre monto acumulado
        IF v_agencia = 'VIAJES ALBERTI' THEN
            v_desc_agen_usd := ROUND(v_monto_acum_usd * 0.12);
        ELSE
            v_desc_agen_usd := 0;
        END IF;

        -- Total = subtotal menos ambos descuentos
        v_total_usd := v_subtotal_usd - v_desc_cons_usd - v_desc_agen_usd;

        -- Guardar en DETALLE_DIARIO_HUESPEDES, convertido a pesos CLP
        INSERT INTO detalle_diario_huespedes (
            id_huesped, nombre, agencia,
            alojamiento, consumos, tours,
            subtotal_pago, descuento_consumos, descuentos_agencia, total
        ) VALUES (
            reg.id_huesped,
            reg.nombre,
            v_agencia,
            reg.alojamiento_usd * p_tipo_cambio,
            v_consumos_usd      * p_tipo_cambio,
            v_tours_usd         * p_tipo_cambio,
            v_subtotal_usd      * p_tipo_cambio,
            v_desc_cons_usd     * p_tipo_cambio,
            v_desc_agen_usd     * p_tipo_cambio,
            v_total_usd         * p_tipo_cambio
        );

        DBMS_OUTPUT.PUT_LINE(reg.id_huesped || ' | ' || reg.nombre ||
                             ' | Total: $' || TO_CHAR(v_total_usd * p_tipo_cambio));
    END LOOP;

    COMMIT;
    DBMS_OUTPUT.PUT_LINE('Proceso completado. Ver DETALLE_DIARIO_HUESPEDES.');

EXCEPTION
    WHEN OTHERS THEN
        ROLLBACK;
        DBMS_OUTPUT.PUT_LINE('Error en el proceso: ' || SQLERRM);
        RAISE;

END PR_CALCULO_HUESPEDES;
/


-- ================================================================
-- SECCION 8: Ejecutar el proceso
-- Fecha de salida: 18/08/2021 | Tipo de cambio: $915 por dolar
-- ================================================================

SET SERVEROUTPUT ON;

EXECUTE PR_CALCULO_HUESPEDES(TO_DATE('18/08/2021', 'DD/MM/YYYY'), 915);


-- Consultas de verificacion
SELECT * FROM detalle_diario_huespedes ORDER BY id_huesped;  -- Figura 3
SELECT * FROM reg_errores              ORDER BY id_error;    -- Figura 4
SELECT * FROM total_consumos           ORDER BY id_huesped;  -- Figura 2
