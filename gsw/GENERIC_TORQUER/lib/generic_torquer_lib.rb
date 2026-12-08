# Library for GENERIC_TORQUER Target
require 'cosmos'
require 'cosmos/script'

#
# Definitions
#
GENERIC_TORQUER_CMD_SLEEP = 0.25
GENERIC_TORQUER_RESPONSE_TIMEOUT = 5
GENERIC_TORQUER_TEST_LOOP_COUNT = 1
GENERIC_TORQUER_DEVICE_LOOP_COUNT = 5

#
# Functions
#
def get_generic_torquer_hk()
    cmd("GENERIC_TORQUER GENERIC_TORQUER_REQ_HK_CC")
    wait_check_packet("GENERIC_TORQUER", "GENERIC_TORQUER_HK_TLM_T", 1, GENERIC_TORQUER_RESPONSE_TIMEOUT)
    sleep(GENERIC_TORQUER_CMD_SLEEP)
end

def generic_torquer_cmd(*command)
    count = tlm("GENERIC_TORQUER GENERIC_TORQUER_HK_TLM_T CMD_COUNT") + 1

    if (count == 256)
        count = 0
    end

    cmd(*command)
    get_generic_torquer_hk()
    current = tlm("GENERIC_TORQUER GENERIC_TORQUER_HK_TLM_T CMD_COUNT")
    if (current != count)
        # Try again
        cmd(*command)
        get_generic_torquer_hk()
        current = tlm("GENERIC_TORQUER GENERIC_TORQUER_HK_TLM_T CMD_COUNT")
        if (current != count)
            # Third times the charm
            cmd(*command)
            get_generic_torquer_hk()
            current = tlm("GENERIC_TORQUER GENERIC_TORQUER_HK_TLM_T CMD_COUNT")
        end
    end
    check("GENERIC_TORQUER GENERIC_TORQUER_HK_TLM_T CMD_COUNT >= #{count}")
end

def enable_generic_torquer()
    # Send command
    generic_torquer_cmd("GENERIC_TORQUER GENERIC_TORQUER_ENABLE_CC")
    # Confirm
    check("GENERIC_TORQUER GENERIC_TORQUER_HK_TLM_T DEVICE_ENABLED == 'ENABLED'")
end

def disable_generic_torquer()
    # Send command
    generic_torquer_cmd("GENERIC_TORQUER GENERIC_TORQUER_DISABLE_CC")
    # Confirm
    check("GENERIC_TORQUER GENERIC_TORQUER_HK_TLM_T DEVICE_ENABLED == 'DISABLED'")
end

def safe_generic_torquer()
    get_generic_torquer_hk()
    state = tlm("GENERIC_TORQUER GENERIC_TORQUER_HK_TLM_T DEVICE_ENABLED")
    if (state != "DISABLED")
        disable_generic_torquer()
    end
end

def confirm_generic_torquer_data()
    dev_cmd_cnt = tlm("GENERIC_TORQUER GENERIC_TORQUER_HK_TLM_T DEVICE_COUNT")
    dev_cmd_err_cnt = tlm("GENERIC_TORQUER GENERIC_TORQUER_HK_TLM_T DEVICE_ERR_COUNT")
    
    get_generic_torquer_hk()
    #Note these checks assume default simulator configuration
    
    cmd_cnt_initial = tlm("GENERIC_TORQUER GENERIC_TORQUER_HK_TLM_T CMD_COUNT")
    trq_num0 = 0
    direction0 = 0
    percent0 = 50
    generic_torquer_cmd("GENERIC_TORQUER GENERIC_TORQUER_PERCENT_ON_CC with TRQNUM #{trq_num0}, DIRECTION #{direction0}, PERCENT_ON #{percent0}")
    wait_check("GENERIC_TORQUER GENERIC_TORQUER_HK_TLM_T CMD_COUNT > #{cmd_cnt_initial}",15)
    cmd_cnt_initial = tlm("GENERIC_TORQUER GENERIC_TORQUER_HK_TLM_T CMD_COUNT")
    generic_torquer_cmd("GENERIC_TORQUER GENERIC_TORQUER_ALL_PERCENT_ON_CC with DIRECTION_0 #{direction0}, PERCENT_ON_0 #{percent0}, DIRECTION_1 #{direction0}, PERCENT_ON_1 #{percent0}, DIRECTION_2 #{direction0}, PERCENT_ON_2 #{percent0}")
    wait_check("GENERIC_TORQUER GENERIC_TORQUER_HK_TLM_T CMD_COUNT > #{cmd_cnt_initial}",15)

    get_generic_torquer_hk()
    check("GENERIC_TORQUER GENERIC_TORQUER_HK_TLM_T DEVICE_COUNT >= #{dev_cmd_cnt}")
    check("GENERIC_TORQUER GENERIC_TORQUER_HK_TLM_T DEVICE_ERR_COUNT == #{dev_cmd_err_cnt}")
end

def confirm_generic_torquer_data_loop()
    GENERIC_TORQUER_DEVICE_LOOP_COUNT.times do |n|
        confirm_generic_torquer_data()
    end
end

#
# Simulator Functions
#
def generic_torquer_prepare_ast()
    # Get to known state
    safe_generic_torquer()

    # Enable
    enable_generic_torquer()

    # Confirm data
    confirm_generic_torquer_data_loop()
end

def generic_torquer_sim_enable()
    cmd("SIM_CMDBUS_BRIDGE GENERIC_TORQUER_SIM_ENABLE")
end

def generic_torquer_sim_disable()
    cmd("SIM_CMDBUS_BRIDGE GENERIC_TORQUER_SIM_DISABLE")
end

def generic_torquer_sim_set_status(status)
    cmd("SIM_CMDBUS_BRIDGE GENERIC_TORQUER_SIM_SET_STATUS with STATUS #{status}")
end

#
# cFS v7 CI_LAB drops a command whose CCSDS length does not match the size of the
# datagram it arrived in, before the command reaches the app, and reports the drop
# with event 8 (CI_LAB_INGEST_LEN_ERR_EID). Send the command and wait for that event.
#
def cmd_expect_ci_lab_len_drop(command, timeout = 5)
    id = subscribe_packet_data([["CFS", "CFE_EVS_PACKET"]])
    begin
        cmd(command)
        deadline = Time.now + timeout
        while Time.now < deadline
            begin
                packet = get_packet(id, true)
            rescue ThreadError
                # No new event yet
                sleep(0.1)
                next
            end
            next if packet.nil?
            if packet.read("PACKETID_APPNAME") == "CI_LAB_APP" and packet.read("PACKETID_EVENTID") == 8
                puts "CI_LAB dropped the command as expected: #{packet.read("MESSAGE").strip}"
                return
            end
        end
        raise CheckError, "No CI_LAB length mismatch event (EID 8) within #{timeout} s for: #{command}"
    ensure
        unsubscribe_packet_data(id)
    end
end
